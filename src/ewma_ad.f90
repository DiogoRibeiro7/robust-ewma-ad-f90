!> EWMA-based streaming anomaly detection with robust variance options.
!> Implements:
!>   - EWMA mean update: m_t = (1-α) m_{t-1} + α x_t
!>   - Variance options:
!>       (A) Classical EWMA variance via squared residuals (adaptive, fast)
!>       (B) Robust scale via EWMA of |residual| (MAD-like), sigma ≈ 1.4826 * MAD
!>   - Optional Huber clipping on residuals to reduce the influence of outliers
!>   - Z-score thresholding for anomaly flags
!
!> References (recent, high-level inspiration):
!>   - Robust streaming variance ideas appear in several 2017–2022 works on online QC and anomaly detection
!>     (e.g., Technometrics / Statistica Sinica articles on robust monitoring and EWMA variants).
!
!> Safe numerics:
!>   - Variance / scale floors to avoid underflow and division by zero
!>   - NaN/Inf guards on inputs
!
!> Fortran standard: 2008
module ewma_ad
  use iso_fortran_env, only: real64
  implicit none
  private

  public :: ewma_ad_params, ewma_ad_state
  public :: init, reset, update, zscore, is_anomaly

  !--- Types -------------------------------------------------------------------

  !> Configuration parameters for the detector.
  type :: ewma_ad_params
     real(real64) :: alpha_mean   = 0.05d0  !< EWMA mean smoothing (0<α≤1). Smaller = smoother.
     real(real64) :: beta_scale   = 0.10d0  !< EWMA scale smoothing (variance or |residual| EWMA).
     real(real64) :: huber_k      = 3.0d0   !< Huber clipping constant in σ-units (<=0 disables).
     real(real64) :: z_threshold  = 3.0d0   !< |z| above this is flagged as anomaly.
     real(real64) :: sigma_floor  = 1.0d-8  !< Numerical floor for scale to avoid division by ~0.
     logical      :: use_robust   = .true.  !< If true: robust-MAD scale; else: classical EWMA var.
     logical      :: debias_var   = .true.  !< If false: keep raw EWMA variance (biased but stable).
     integer      :: warmup_min   = 20      !< Samples required before enabling anomaly flags.
  end type ewma_ad_params

  !> Mutable streaming state.
  type :: ewma_ad_state
     ! Parameters snapshot
     type(ewma_ad_params) :: cfg

     ! Counters
     integer :: n_seen = 0                 !< number of processed observations

     ! Location (EWMA mean)
     real(real64) :: mean = 0.0_real64

     ! Scale representation:
     !   If cfg%use_robust = true:
     !       mad_ewma = EWMA of |residual|; sigma ≈ 1.4826 * mad_ewma
     !   Else:
     !       var_ewma = EWMA of squared residual; sigma = sqrt(var_ewma)
     real(real64) :: mad_ewma = 0.0_real64
     real(real64) :: var_ewma = 0.0_real64

     ! Cached last z to inspect if needed
     real(real64) :: last_z   = 0.0_real64

     ! Internal: whether mean/scale initialized from data
     logical :: initialized = .false.
  end type ewma_ad_state

contains

  !--- Helpers -----------------------------------------------------------------

  pure logical function is_finite(x) result(ok)
    real(real64), intent(in) :: x
    ok = (x == x) .and. (abs(x) < huge(x))
  end function is_finite

  pure real(real64) function huber_clip(r, sigma, k) result(rc)
    !> Huber clip residual r using scale sigma and constant k.
    real(real64), intent(in) :: r, sigma, k
    real(real64) :: th
    if (k <= 0.0_real64) then
       rc = r
       return
    end if
    th = k * max(sigma, 0.0_real64)
    if (th <= 0.0_real64) then
       rc = r
    else
       rc = sign(min(abs(r), th), r)
    end if
  end function huber_clip

  pure real(real64) function robust_sigma_from_mad(mad_val) result(s)
    !> Convert MAD to sigma under normality: sigma ≈ 1.4826 * MAD
    real(real64), intent(in) :: mad_val
    s = 1.4826_real64 * mad_val
  end function robust_sigma_from_mad

  !--- API ---------------------------------------------------------------------

  !> Initialize state with given params. Optionally “seed” with a starting value x0.
  subroutine init(state, params, x0, use_seed)
    type(ewma_ad_state),  intent(inout) :: state
    type(ewma_ad_params), intent(in)    :: params
    real(real64),         intent(in),   optional :: x0
    logical,              intent(in),   optional :: use_seed

    state%cfg = params
    call reset(state)

    if (present(x0)) then
       if (.not. is_finite(x0)) return
       if (present(use_seed)) then
          if (use_seed) then
             ! Seed mean and scale from first value (scale starts minimal but nonzero).
             state%mean = x0
             if (state%cfg%use_robust) then
                state%mad_ewma = 0.0_real64
             else
                state%var_ewma = max(state%cfg%sigma_floor**2, 0.0_real64)
             end if
             state%initialized = .true.
          end if
       end if
    end if
  end subroutine init

  !> Reset state counters and statistics; keep parameters intact.
  subroutine reset(state)
    type(ewma_ad_state), intent(inout) :: state
    state%n_seen      = 0
    state%mean        = 0.0_real64
    state%mad_ewma    = 0.0_real64
    state%var_ewma    = 0.0_real64
    state%last_z      = 0.0_real64
    state%initialized = .false.
  end subroutine reset

  !> Update with one new observation.
  !! Returns:
  !!   z_out      — current z-score (location-normalized by current scale)
  !!   flagged    — true if |z_out| >= z_threshold AND warm-up satisfied
  subroutine update(state, x, z_out, flagged)
    type(ewma_ad_state), intent(inout) :: state
    real(real64),        intent(in)    :: x
    real(real64),        intent(out)   :: z_out
    logical,             intent(out)   :: flagged

    real(real64) :: alpha, beta, r, r_clip, sigma_now, mean_prev
    real(real64) :: var_raw, var_debiased
    logical      :: warm_ok

    ! Guard against NaN/Inf inputs: ignore and return no-flag.
    if (.not. is_finite(x)) then
       z_out  = 0.0_real64
       flagged = .false.
       return
    end if

    alpha = max(1.0d-12, min(1.0d0, state%cfg%alpha_mean))
    beta  = max(1.0d-12, min(1.0d0, state%cfg%beta_scale))

    ! Initialize from first value if needed
    if (.not. state%initialized) then
       state%mean        = x
       state%mad_ewma    = 0.0_real64
       state%var_ewma    = max(state%cfg%sigma_floor**2, 0.0_real64)
       state%initialized = .true.
       state%n_seen      = 1
       z_out   = 0.0_real64
       flagged = .false.
       state%last_z = z_out
       return
    end if

    state%n_seen = state%n_seen + 1

    ! Save previous mean for classical variance update if needed
    mean_prev = state%mean

    ! Update EWMA mean first (location)
    state%mean = (1.0d0 - alpha) * state%mean + alpha * x

    ! Residual against current location estimate
    r = x - state%mean

    ! Compute current scale estimate to form a z-score
    if (state%cfg%use_robust) then
       ! Robust: track EWMA of absolute residuals (MAD proxy)
       ! Optionally Huber-clip residual to reduce outlier effect in the scale update
       r_clip = huber_clip(r, max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor), state%cfg%huber_k)
       state%mad_ewma = (1.0d0 - beta) * state%mad_ewma + beta * abs(r_clip)
       sigma_now = max(robust_sigma_from_mad(state%mad_ewma), state%cfg%sigma_floor)
    else
       ! Classical EWMA variance: use residual to previous mean to reduce bias
       var_raw = (1.0d0 - beta) * state%var_ewma + beta * (x - mean_prev)**2
       if (state%cfg%debias_var) then
          ! Simple de-bias for initial growth: divide by (1 - (1 - beta)^{n})
          ! Prevent tiny denominators during the first steps.
          var_debiased = var_raw
          if (state%n_seen > 1) then
             var_debiased = var_raw / max(1.0d-4, (1.0d0 - (1.0d0 - beta)**real(state%n_seen,real64)))
          end if
          state%var_ewma = var_debiased
       else
          state%var_ewma = var_raw
       end if
       state%var_ewma = max(state%var_ewma, state%cfg%sigma_floor**2)
       sigma_now = sqrt(state%var_ewma)
    end if

    ! Compute z-score using current location and scale
    if (sigma_now <= state%cfg%sigma_floor) then
       z_out = 0.0_real64
    else
       z_out = (x - state%mean) / sigma_now
    end if
    state%last_z = z_out

    ! Warm-up gate: avoid flagging before we have enough data
    warm_ok = (state%n_seen >= state%cfg%warmup_min)

    flagged = warm_ok .and. (abs(z_out) >= state%cfg%z_threshold)
  end subroutine update

  !> Get last computed z-score (useful after `update`).
  pure function zscore(state) result(z)
    type(ewma_ad_state), intent(in) :: state
    real(real64) :: z
    z = state%last_z
  end function zscore

  !> Convenience: returns whether the last z-score crosses the threshold (ignores warm-up).
  pure logical function is_anomaly(state) result(flag)
    type(ewma_ad_state), intent(in) :: state
    flag = (abs(state%last_z) >= state%cfg%z_threshold)
  end function is_anomaly

end module ewma_ad
