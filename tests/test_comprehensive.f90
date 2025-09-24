program test_comprehensive
  use iso_fortran_env, only: real64, output_unit, error_unit
  use ewma_ad
  implicit none

  integer :: total_tests = 0
  integer :: passed_tests = 0
  logical :: all_passed = .true.

  write(output_unit, '(a)') '================================='
  write(output_unit, '(a)') 'COMPREHENSIVE TEST SUITE'
  write(output_unit, '(a)') '================================='

  ! Run all test suites
  call test_parameter_validation()
  call test_variance_methods()
  call test_adaptive_thresholding()
  call test_batch_processing()
  call test_state_serialization()
  call test_edge_cases()
  call test_statistical_properties()

  ! Report final results
  write(output_unit, '(a)') ''
  write(output_unit, '(a)') '================================='
  write(output_unit, '(a)') 'FINAL TEST RESULTS'
  write(output_unit, '(a)') '================================='
  write(output_unit, '(a,i0,a,i0)') 'Tests passed: ', passed_tests, ' / ', total_tests
  
  if (all_passed) then
     write(output_unit, '(a)') 'ALL TESTS PASSED! ✓'
     stop 0
  else
     write(output_unit, '(a)') 'SOME TESTS FAILED! ✗'
     stop 1
  end if

contains

  !> Test helper subroutines
  subroutine run_test(test_name, test_result)
    character(len=*), intent(in) :: test_name
    logical, intent(in) :: test_result
    
    total_tests = total_tests + 1
    if (test_result) then
       passed_tests = passed_tests + 1
       write(output_unit, '(a,a,a)') 'PASS: ', test_name, ' ✓'
    else
       write(output_unit, '(a,a,a)') 'FAIL: ', test_name, ' ✗'
       all_passed = .false.
    end if
  end subroutine run_test

  !> Test parameter validation
  subroutine test_parameter_validation()
    type(ewma_ad_params) :: cfg
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing parameter validation...'

    ! Test valid parameters
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 20
    cfg%sigma_floor = 1.0d-8
    cfg%var_method = VAR_METHOD_ROBUST
    result = validate_params(cfg)
    call run_test("Valid parameters", result)

    ! Test invalid alpha
    cfg%alpha_mean = 0.0d0  ! Invalid: must be > 0
    result = .not. validate_params(cfg)
    call run_test("Invalid alpha_mean (0)", result)

    cfg%alpha_mean = 1.5d0  ! Invalid: must be <= 1
    result = .not. validate_params(cfg)
    call run_test("Invalid alpha_mean (>1)", result)

    ! Test invalid variance method
    cfg%alpha_mean = 0.05d0  ! Reset to valid
    cfg%var_method = 0  ! Invalid
    result = .not. validate_params(cfg)
    call run_test("Invalid var_method", result)

    ! Test invalid warmup
    cfg%var_method = VAR_METHOD_ROBUST  ! Reset to valid
    cfg%warmup_min = 0  ! Invalid
    result = .not. validate_params(cfg)
    call run_test("Invalid warmup_min", result)
  end subroutine test_parameter_validation

  !> Test different variance methods
  subroutine test_variance_methods()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state_classical, state_robust, state_welford
    real(real64) :: z1, z2, z3
    logical :: flag1, flag2, flag3
    integer :: i
    real(real64) :: x
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing variance methods...'

    ! Setup configurations for each method
    cfg%alpha_mean = 0.1d0
    cfg%beta_scale = 0.1d0
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 5

    ! Classical method
    cfg%var_method = VAR_METHOD_CLASSICAL
    call init(state_classical, cfg)

    ! Robust method
    cfg%var_method = VAR_METHOD_ROBUST
    call init(state_robust, cfg)

    ! Welford method
    cfg%var_method = VAR_METHOD_WELFORD
    call init(state_welford, cfg)

    ! Feed same data to all methods
    do i = 1, 100
       if (i <= 50) then
          x = real(i, real64) * 0.1d0  ! Linear trend
       else
          x = 5.0d0 + sin(real(i-50, real64) * 0.2d0)  ! Step + oscillation
       end if

       call update(state_classical, x, z1, flag1)
       call update(state_robust, x, z2, flag2)
       call update(state_welford, x, z3, flag3)
    end do

    ! Test that all methods produce reasonable results
    result = (abs(z1) < 10.0d0) .and. (abs(z2) < 10.0d0) .and. (abs(z3) < 10.0d0)
    call run_test("All variance methods produce finite z-scores", result)

    ! Test that methods detect the step change
    x = 20.0d0  ! Large outlier
    call update(state_classical, x, z1, flag1)
    call update(state_robust, x, z2, flag2)
    call update(state_welford, x, z3, flag3)

    result = flag1 .or. flag2 .or. flag3
    call run_test("At least one method detects large outlier", result)
  end subroutine test_variance_methods

  !> Test adaptive thresholding
  subroutine test_adaptive_thresholding()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state
    real(real64) :: z, initial_threshold, final_threshold
    logical :: flag
    integer :: i
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing adaptive thresholding...'

    cfg%alpha_mean = 0.1d0
    cfg%beta_scale = 0.1d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 10
    cfg%adaptive_threshold = .true.

    call init(state, cfg)
    initial_threshold = state%adaptive_z_threshold

    ! Feed data with many outliers to trigger threshold adaptation
    do i = 1, 200
       if (mod(i, 10) == 0) then
          call update(state, 10.0d0, z, flag)  ! Outlier every 10 samples
       else
          call update(state, 0.0d0, z, flag)   ! Normal data
       end if
    end do

    final_threshold = state%adaptive_z_threshold

    ! Threshold should have adapted (increased due to high anomaly rate)
    result = final_threshold > initial_threshold
    call run_test("Adaptive threshold increases with high anomaly rate", result)
  end subroutine test_adaptive_thresholding

  !> Test batch processing
  subroutine test_batch_processing()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state1, state2
    real(real64), parameter :: test_data(10) = [1.0d0, 2.0d0, 3.0d0, 4.0d0, 5.0d0, &
                                                6.0d0, 7.0d0, 8.0d0, 9.0d0, 10.0d0]
    real(real64) :: z_batch(10), z_individual(10)
    logical :: flags_batch(10), flags_individual(10)
    real(real64) :: z_single
    logical :: flag_single
    integer :: i
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing batch processing...'

    cfg%alpha_mean = 0.2d0
    cfg%beta_scale = 0.2d0
    cfg%var_method = VAR_METHOD_CLASSICAL
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 3

    ! Process as batch
    call init(state1, cfg)
    call update_batch(state1, test_data, z_batch, flags_batch)

    ! Process individually
    call init(state2, cfg)
    do i = 1, 10
       call update(state2, test_data(i), z_individual(i), flags_individual(i))
    end do

    ! Results should be identical
    result = all(abs(z_batch - z_individual) < 1.0d-10) .and. &
             all(flags_batch .eqv. flags_individual)
    call run_test("Batch processing matches individual processing", result)
  end subroutine test_batch_processing

  !> Test state serialization
  subroutine test_state_serialization()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state1, state2
    real(real64) :: export_values(20), z1, z2
    logical :: flag1, flag2, success
    integer :: i
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing state serialization...'

    cfg%alpha_mean = 0.1d0
    cfg%beta_scale = 0.1d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 5

    ! Initialize and run detector
    call init(state1, cfg)
    do i = 1, 50
       call update(state1, sin(real(i, real64) * 0.1d0), z1, flag1)
    end do

    ! Export state
    call export_state(state1, export_values, success)
    result = success
    call run_test("State export successful", result)

    if (success) then
       ! Create new detector and import state
       call init(state2, cfg)
       call import_state(state2, export_values, success)
       
       result = success
       call run_test("State import successful", result)
       
       if (success) then
          ! Test that both detectors produce same results
          call update(state1, 5.0d0, z1, flag1)
          call update(state2, 5.0d0, z2, flag2)
          
          result = (abs(z1 - z2) < 1.0d-10) .and. (flag1 .eqv. flag2)
          call run_test("Imported state produces identical results", result)
       end if
    end if
  end subroutine test_state_serialization

  !> Test edge cases and error handling
  subroutine test_edge_cases()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state
    real(real64) :: z, nan_value, inf_value
    logical :: flag
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing edge cases...'

    cfg%alpha_mean = 0.1d0
    cfg%beta_scale = 0.1d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 5

    call init(state, cfg)

    ! Test with NaN input
    nan_value = 0.0d0
    nan_value = nan_value / 0.0d0  ! Create NaN
    call update(state, nan_value, z, flag)
    result = .not. state%has_error  ! Should handle gracefully
    call run_test("Handles NaN input gracefully", result)

    ! Test with very large values
    call update(state, 1.0d30, z, flag)
    result = is_finite(z)
    call run_test("Handles very large input", result)

    ! Test with very small values
    call update(state, 1.0d-30, z, flag)
    result = is_finite(z)
    call run_test("Handles very small input", result)

    ! Test with zero variance scenario
    call reset(state)
    call init(state, cfg)
    do i = 1, 100
       call update(state, 1.0d0, z, flag)  ! Constant input
    end do
    result = is_finite(z) .and. (.not. flag)  ! Should not flag constant data
    call run_test("Handles constant input (zero variance)", result)
  end subroutine test_edge_cases

  !> Test statistical properties
  subroutine test_statistical_properties()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: state
    type(ewma_ad_stats) :: stats
    real(real64) :: z, mean_estimate, x
    logical :: flag
    integer :: i, n_samples, n_anomalies
    logical :: result

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Testing statistical properties...'

    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.1d0
    cfg%var_method = VAR_METHOD_WELFORD
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 10

    call init(state, cfg)
    n_samples = 1000
    n_anomalies = 0

    ! Feed normal data N(5, 1)
    do i = 1, n_samples
       call random_normal(x)
       x = 5.0d0 + x  ! Shift to mean=5
       call update(state, x, z, flag)
       if (flag) n_anomalies = n_anomalies + 1
    end do

    stats = get_statistics(state)
    mean_estimate = stats%mean_value

    ! Test that mean estimate converges to true mean (5.0)
    result = abs(mean_estimate - 5.0d0) < 0.5d0
    call run_test("Mean estimate converges correctly", result)

    ! Test that anomaly rate is reasonable (should be ~0.3% for 3-sigma)
    result = (real(n_anomalies, real64) / real(n_samples, real64)) < 0.05d0
    call run_test("Anomaly rate is reasonable for normal data", result)

    ! Test statistics consistency
    result = (stats%n_processed == n_samples) .and. &
             (stats%n_anomalies == n_anomalies) .and. &
             (stats%min_value < stats%max_value)
    call run_test("Statistics are consistent", result)
  end subroutine test_statistical_properties

  !> Generate standard normal random variable using Box-Muller
  subroutine random_normal(z)
    real(real64), intent(out) :: z
    real(real64), save :: spare
    logical, save :: has_spare = .false.
    real(real64) :: u1, u2, mag
    
    if (has_spare) then
       z = spare
       has_spare = .false.
    else
       do
          call random_number(u1)
          call random_number(u2)
          u1 = 2.0d0 * u1 - 1.0d0
          u2 = 2.0d0 * u2 - 1.0d0
          mag = u1**2 + u2**2
          if (mag < 1.0d0 .and. mag > 0.0d0) exit
       end do
       
       mag = sqrt(-2.0d0 * log(mag) / mag)
       z = u1 * mag
       spare = u2 * mag
       has_spare = .true.
    end if
  end subroutine random_normal

  !> Check if value is finite
  pure logical function is_finite(x) result(ok)
    real(real64), intent(in) :: x
    ok = (x == x) .and. (abs(x) < huge(x))
  end function is_finite

end program test_comprehensive
