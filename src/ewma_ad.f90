!> EWMA-based streaming anomaly detection with robust variance options.
!> 
!> This module implements exponentially weighted moving average (EWMA) based
!> anomaly detection for streaming data with the following features:
!>   - EWMA mean update: m_t = (1-α) m_{t-1} + α x_t
!>   - Multiple variance estimation methods:
!>       (A) Classical EWMA variance via squared residuals (adaptive, fast)
!>       (B) Robust scale via EWMA of |residual| (MAD-like), sigma ≈ 1.4826 * MAD
!>       (C) Welford's online variance for exact computation
!>   - Optional Huber clipping on residuals to reduce outlier influence
!>   - Multiple anomaly detection methods (z-score, quantile-based)
!>   - Adaptive thresholding based on recent anomaly rates
!>   - Comprehensive validation and error handling
!
!> References:
!>   - Roberts, S.W. (1959) Control chart tests based on geometric moving averages
!>   - Huber, P.J. (1964) Robust estimation of a location parameter
!>   - Welford, B.P. (1962) Note on a method for calculating corrected sums of squares and products
!>   - Rousseeuw & Croux (1993) Alternatives to the median absolute deviation
!
module ewma_ad
  use iso_fortran_env, only: real64, int32, error_unit
  implicit none
  private

  ! Public types and procedures
  public :: ewma_ad_params, ewma_ad_state, ewma_ad_stats
  public :: init, reset, update, update_batch, zscore, is_anomaly
  public :: get_statistics, validate_params, set_adaptive_threshold
  public :: export_state, import_state
  ! Export variance method constants
  public :: VAR_METHOD_CLASSICAL, VAR_METHOD_ROBUST, VAR_METHOD_WELFORD

  ! Constants
  real(real64), parameter :: PI = acos(-1.0_real64)
  real(real64), parameter :: MAD_TO_SIGMA = 1.4826_real64  ! Normal distribution conversion
  real(real64), parameter :: SQRT_2PI = sqrt(2.0_real64 * PI)
  real(real64), parameter :: EPSILON = 2.2204460492503131d-16  ! Smallest positive number such that 1.0 + EPSILON /= 1.0
  integer, parameter :: MAX_WARMUP = 1000  ! Sanity limit

  ! Enumeration for variance methods
  integer, parameter :: VAR_METHOD_CLASSICAL = 1
  integer, parameter :: VAR_METHOD_ROBUST = 2
  integer, parameter :: VAR_METHOD_WELFORD = 3

  !--- Types -------------------------------------------------------------------

  !> Configuration parameters for the detector.
  type :: ewma_ad_params
     real(real64) :: alpha_mean   = 0.05d0  !< EWMA mean smoothing (0<α≤1)
     real(real64) :: beta_scale   = 0.10d0  !< EWMA scale smoothing
     real(real64) :: huber_k      = 3.0d0   !< Huber clipping constant (≤0 disables)
     real(real64) :: z_threshold  = 3.0d0   !< |z| threshold for anomaly flagging
     real(real64) :: sigma_floor  = 1.0d-8  !< Numerical floor for scale
     integer      :: var_method   = VAR_METHOD_ROBUST  !< Variance estimation method
     logical      :: debias_var   = .true.  !< Apply bias correction to variance
     logical      :: adaptive_threshold = .false.  !< Enable adaptive thresholding
     integer      :: warmup_min   = 20      !< Minimum warmup samples
     real(real64) :: outlier_quantile = 0.95d0  !< Quantile for outlier detection
  end type ewma_ad_params

  !> Runtime statistics for monitoring
  type :: ewma_ad_stats
     integer      :: n_processed = 0        !< Total samples processed
     integer      :: n_anomalies = 0        !< Total anomalies detected
     real(real64) :: anomaly_rate = 0.0_real64  !< Recent anomaly rate
     real(real64) :: mean_value = 0.0_real64    !< Current mean estimate
     real(real64) :: scale_value = 0.0_real64   !< Current scale estimate
     real(real64) :: min_value = huge(1.0_real64)   !< Minimum observed value
     real(real64) :: max_value = -huge(1.0_real64)  !< Maximum observed value
  end type ewma_ad_stats

  !> Mutable streaming state.
  type :: ewma_ad_state
     ! Parameters snapshot
     type(ewma_ad_params) :: cfg
     type(ewma_ad_stats)  :: stats

     ! Counters
     integer :: n_seen = 0                 !< Number of processed observations
     integer :: n_warmup_flags = 0         !< Flags during warmup (for validation)

     ! Location (EWMA mean)
     real(real64) :: mean = 0.0_real64

     ! Scale representations
     real(real64) :: mad_ewma = 0.0_real64  !< EWMA of |residual| for robust method
     real(real64) :: var_ewma = 0.0_real64  !< EWMA of squared residual
     real(real64) :: welford_m2 = 0.0_real64  !< Welford's M2 for online variance
     real(real64) :: welford_mean = 0.0_real64 !< Welford's mean for comparison

     ! Adaptive thresholding
     real(real64) :: adaptive_z_threshold = 3.0_real64
     integer      :: recent_anomaly_window = 100
     integer      :: recent_anomaly_count = 0

     ! Cached values
     real(real64) :: last_z = 0.0_real64   !< Last computed z-score
     real(real64) :: last_x = 0.0_real64   !< Last input value

     ! State flags
     logical :: initialized = .false.       !< Whether state is initialized
     logical :: has_error = .false.        !< Error state flag
  end type ewma_ad_state

contains

  !--- Input Validation --------------------------------------------------------

  pure logical function is_finite(x) result(ok)
    real(real64), intent(in) :: x
    ok = (x == x) .and. (abs(x) < huge(x))
  end function is_finite

  pure logical function is_valid_probability(p) result(ok)
    real(real64), intent(in) :: p
    ok = is_finite(p) .and. (p > 0.0_real64) .and. (p <= 1.0_real64)
  end function is_valid_probability

  !> Validate configuration parameters
  function validate_params(params) result(is_valid)
    type(ewma_ad_params), intent(in) :: params
    logical :: is_valid

    is_valid = .true.

    ! Check smoothing parameters
    if (.not. is_valid_probability(params%alpha_mean)) then
       write(error_unit, '(a)') 'ERROR: alpha_mean must be in (0,1]'
       is_valid = .false.
    end if

    if (.not. is_valid_probability(params%beta_scale)) then
       write(error_unit, '(a)') 'ERROR: beta_scale must be in (0,1]'
       is_valid = .false.
    end if

    ! Check thresholds
    if (.not. is_finite(params%z_threshold) .or. params%z_threshold <= 0.0_real64) then
       write(error_unit, '(a)') 'ERROR: z_threshold must be positive and finite'
       is_valid = .false.
    end if

    if (.not. is_finite(params%sigma_floor) .or. params%sigma_floor <= 0.0_real64) then
       write(error_unit, '(a)') 'ERROR: sigma_floor must be positive and finite'
       is_valid = .false.
    end if

    ! Check warmup
    if (params%warmup_min < 1 .or. params%warmup_min > MAX_WARMUP) then
       write(error_unit, '(a,i0,a,i0)') 'ERROR: warmup_min must be in [1,', MAX_WARMUP, ']'
       is_valid = .false.
    end if

    ! Check variance method
    if (params%var_method < 1 .or. params%var_method > 3) then
       write(error_unit, '(a)') 'ERROR: var_method must be 1 (classical), 2 (robust), or 3 (welford)'
       is_valid = .false.
    end if

    ! Check quantile
    if (.not. is_valid_probability(params%outlier_quantile) .or. &
        params%outlier_quantile <= 0.5_real64) then
       write(error_unit, '(a)') 'ERROR: outlier_quantile must be in (0.5,1]'
       is_valid = .false.
    end if
  end function validate_params

  !--- Robust Statistics -------------------------------------------------------

  pure real(real64) function huber_clip(r, sigma, k) result(rc)
    !> Apply Huber clipping to residual r
    real(real64), intent(in) :: r, sigma, k
    real(real64) :: threshold

    if (k <= 0.0_real64 .or. sigma <= 0.0_real64) then
       rc = r
       return
    end if

    threshold = k * sigma
    if (abs(r) <= threshold) then
       rc = r
    else
       rc = sign(threshold, r)
    end if
  end function huber_clip

  pure real(real64) function robust_sigma_from_mad(mad_val) result(sigma)
    !> Convert MAD to sigma estimate under normality assumption
    real(real64), intent(in) :: mad_val
    sigma = MAD_TO_SIGMA * max(mad_val, 0.0_real64)
  end function robust_sigma_from_mad

  pure real(real64) function welford_variance(m2, n) result(var)
    !> Compute variance from Welford's M2 statistic
    real(real64), intent(in) :: m2
    integer, intent(in) :: n
    
    if (n <= 1) then
       var = 0.0_real64
    else
       var = m2 / real(n - 1, real64)
    end if
  end function welford_variance

  !--- State Management --------------------------------------------------------

  !> Initialize detector state with validation
  subroutine init(state, params, x0)
    type(ewma_ad_state), intent(inout) :: state
    type(ewma_ad_params), intent(in) :: params
    real(real64), intent(in), optional :: x0

    ! Validate parameters
    if (.not. validate_params(params)) then
       state%has_error = .true.
       return
    end if

    state%cfg = params
    call reset(state)

    ! Optional initialization with first value
    if (present(x0)) then
       if (is_finite(x0)) then
          state%mean = x0
          state%welford_mean = x0
          state%last_x = x0
          state%stats%min_value = x0
          state%stats%max_value = x0
          state%initialized = .true.
       end if
    end if

    state%adaptive_z_threshold = params%z_threshold
  end subroutine init

  !> Reset state while preserving configuration
  subroutine reset(state)
    type(ewma_ad_state), intent(inout) :: state
    
    state%n_seen = 0
    state%n_warmup_flags = 0
    state%mean = 0.0_real64
    state%mad_ewma = 0.0_real64
    state%var_ewma = 0.0_real64
    state%welford_m2 = 0.0_real64
    state%welford_mean = 0.0_real64
    state%last_z = 0.0_real64
    state%last_x = 0.0_real64
    state%initialized = .false.
    state%has_error = .false.
    state%recent_anomaly_count = 0

    ! Reset statistics
    state%stats%n_processed = 0
    state%stats%n_anomalies = 0
    state%stats%anomaly_rate = 0.0_real64
    state%stats%mean_value = 0.0_real64
    state%stats%scale_value = 0.0_real64
    state%stats%min_value = huge(1.0_real64)
    state%stats%max_value = -huge(1.0_real64)
  end subroutine reset

  !--- Core Algorithm ----------------------------------------------------------

  !> Process single observation
  subroutine update(state, x, z_out, flagged)
    type(ewma_ad_state), intent(inout) :: state
    real(real64), intent(in) :: x
    real(real64), intent(out) :: z_out
    logical, intent(out) :: flagged

    real(real64) :: alpha, beta, residual, clipped_residual
    real(real64) :: sigma_current, mean_prev, delta, delta2
    logical :: warm_enough

    ! Initialize outputs
    z_out = 0.0_real64
    flagged = .false.

    ! Check for errors and invalid input
    if (state%has_error .or. .not. is_finite(x)) then
       return
    end if

    ! Extract smoothing parameters with bounds checking
    alpha = max(EPSILON, min(1.0_real64, state%cfg%alpha_mean))
    beta = max(EPSILON, min(1.0_real64, state%cfg%beta_scale))

    ! First observation initialization
    if (.not. state%initialized) then
       state%mean = x
       state%welford_mean = x
       state%last_x = x
       state%stats%min_value = x
       state%stats%max_value = x
       state%initialized = .true.
       state%n_seen = 1
       state%stats%n_processed = 1
       return
    end if

    ! Update counters
    state%n_seen = state%n_seen + 1
    state%stats%n_processed = state%stats%n_processed + 1

    ! Update min/max tracking
    state%stats%min_value = min(state%stats%min_value, x)
    state%stats%max_value = max(state%stats%max_value, x)

    ! Save previous values for variance calculations
    mean_prev = state%mean

    ! Update EWMA mean
    state%mean = (1.0_real64 - alpha) * state%mean + alpha * x

    ! Update Welford's statistics for comparison/validation
    delta = x - state%welford_mean
    state%welford_mean = state%welford_mean + delta / real(state%n_seen, real64)
    delta2 = x - state%welford_mean
    state%welford_m2 = state%welford_m2 + delta * delta2

    ! Compute residual and update scale estimate based on method
    residual = x - state%mean
    
    select case (state%cfg%var_method)
    case (VAR_METHOD_CLASSICAL)
       ! Classical EWMA variance using previous mean to reduce bias
       state%var_ewma = (1.0_real64 - beta) * state%var_ewma + &
                        beta * (x - mean_prev)**2
       
       if (state%cfg%debias_var .and. state%n_seen > 1) then
          state%var_ewma = state%var_ewma / &
                          max(EPSILON, 1.0_real64 - (1.0_real64 - beta)**state%n_seen)
       end if
       
       state%var_ewma = max(state%var_ewma, state%cfg%sigma_floor**2)
       sigma_current = sqrt(state%var_ewma)

    case (VAR_METHOD_ROBUST)
       ! Robust MAD-based scale with optional Huber clipping
       clipped_residual = huber_clip(residual, &
                                   max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor), &
                                   state%cfg%huber_k)
       state%mad_ewma = (1.0_real64 - beta) * state%mad_ewma + beta * abs(clipped_residual)
       sigma_current = max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor)

    case (VAR_METHOD_WELFORD)
       ! Welford's exact online variance
       sigma_current = sqrt(max(welford_variance(state%welford_m2, state%n_seen), &
                               state%cfg%sigma_floor**2))

    case default
       ! Fallback to robust method
       clipped_residual = huber_clip(residual, &
                                   max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor), &
                                   state%cfg%huber_k)
       state%mad_ewma = (1.0_real64 - beta) * state%mad_ewma + beta * abs(clipped_residual)
       sigma_current = max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor)
    end select

    ! Compute z-score
    if (sigma_current > state%cfg%sigma_floor) then
       z_out = residual / sigma_current
    else
       z_out = 0.0_real64
    end if

    ! Cache values
    state%last_z = z_out
    state%last_x = x
    state%stats%mean_value = state%mean
    state%stats%scale_value = sigma_current

    ! Check warmup condition
    warm_enough = (state%n_seen >= state%cfg%warmup_min)

    ! Determine anomaly flag
    if (state%cfg%adaptive_threshold) then
       flagged = warm_enough .and. (abs(z_out) >= state%adaptive_z_threshold)
    else
       flagged = warm_enough .and. (abs(z_out) >= state%cfg%z_threshold)
    end if

    ! Update anomaly statistics
    if (flagged) then
       state%stats%n_anomalies = state%stats%n_anomalies + 1
       state%recent_anomaly_count = state%recent_anomaly_count + 1
    end if

    ! Track warmup flags for diagnostics
    if (.not. warm_enough .and. abs(z_out) >= state%cfg%z_threshold) then
       state%n_warmup_flags = state%n_warmup_flags + 1
    end if

    ! Update anomaly rate (sliding window)
    if (state%stats%n_processed >= state%recent_anomaly_window) then
       state%stats%anomaly_rate = real(state%recent_anomaly_count, real64) / &
                                  real(state%recent_anomaly_window, real64)
       ! Reset for next window
       if (mod(state%stats%n_processed, state%recent_anomaly_window) == 0) then
          state%recent_anomaly_count = 0
       end if
    end if
  end subroutine update

  !> Process batch of observations
  subroutine update_batch(state, x_batch, z_batch, flags_batch)
    type(ewma_ad_state), intent(inout) :: state
    real(real64), intent(in) :: x_batch(:)
    real(real64), intent(out) :: z_batch(:)
    logical, intent(out) :: flags_batch(:)
    
    integer :: i, n
    
    n = size(x_batch)
    if (size(z_batch) /= n .or. size(flags_batch) /= n) then
       state%has_error = .true.
       return
    end if
    
    do i = 1, n
       call update(state, x_batch(i), z_batch(i), flags_batch(i))
       if (state%has_error) exit
    end do
  end subroutine update_batch

  !--- Adaptive Thresholding ---------------------------------------------------

  !> Update adaptive threshold based on recent anomaly rates
  subroutine set_adaptive_threshold(state, target_rate)
    type(ewma_ad_state), intent(inout) :: state
    real(real64), intent(in), optional :: target_rate
    
    real(real64) :: target, adjustment_factor
    
    target = 0.05_real64  ! Default 5% anomaly rate
    if (present(target_rate)) target = max(0.001_real64, min(0.5_real64, target_rate))
    
    if (state%stats%anomaly_rate > target * 1.5_real64) then
       ! Too many anomalies, increase threshold
       adjustment_factor = 1.1_real64
    else if (state%stats%anomaly_rate < target * 0.5_real64) then
       ! Too few anomalies, decrease threshold
       adjustment_factor = 0.95_real64
    else
       adjustment_factor = 1.0_real64
    end if
    
    state%adaptive_z_threshold = state%adaptive_z_threshold * adjustment_factor
    state%adaptive_z_threshold = max(1.5_real64, min(6.0_real64, state%adaptive_z_threshold))
  end subroutine set_adaptive_threshold

  !--- Query Functions ---------------------------------------------------------

  !> Get last computed z-score
  pure function zscore(state) result(z)
    type(ewma_ad_state), intent(in) :: state
    real(real64) :: z
    z = state%last_z
  end function zscore

  !> Check if last observation was anomalous
  pure logical function is_anomaly(state) result(flag)
    type(ewma_ad_state), intent(in) :: state
    if (state%cfg%adaptive_threshold) then
       flag = (abs(state%last_z) >= state%adaptive_z_threshold)
    else
       flag = (abs(state%last_z) >= state%cfg%z_threshold)
    end if
  end function is_anomaly

  !> Get comprehensive statistics
  function get_statistics(state) result(stats)
    type(ewma_ad_state), intent(in) :: state
    type(ewma_ad_stats) :: stats
    stats = state%stats
  end function get_statistics

  !--- State Serialization -----------------------------------------------------

  !> Export state for persistence (simplified version)
  subroutine export_state(state, values, success)
    type(ewma_ad_state), intent(in) :: state
    real(real64), intent(out) :: values(:)
    logical, intent(out) :: success
    
    success = .false.
    if (size(values) < 10) return
    
    values(1) = real(state%n_seen, real64)
    values(2) = state%mean
    values(3) = state%mad_ewma
    values(4) = state%var_ewma
    values(5) = state%welford_m2
    values(6) = state%welford_mean
    values(7) = state%last_z
    values(8) = state%last_x
    values(9) = state%adaptive_z_threshold
    values(10) = merge(1.0_real64, 0.0_real64, state%initialized)
    
    success = .true.
  end subroutine export_state

  !> Import state from persistence
  subroutine import_state(state, values, success)
    type(ewma_ad_state), intent(inout) :: state
    real(real64), intent(in) :: values(:)
    logical, intent(out) :: success
    
    success = .false.
    if (size(values) < 10) return
    
    state%n_seen = int(values(1))
    state%mean = values(2)
    state%mad_ewma = values(3)
    state%var_ewma = values(4)
    state%welford_m2 = values(5)
    state%welford_mean = values(6)
    state%last_z = values(7)
    state%last_x = values(8)
    state%adaptive_z_threshold = values(9)
    state%initialized = (values(10) > 0.5_real64)
    
    success = .true.
  end subroutine import_state

end module ewma_ad
