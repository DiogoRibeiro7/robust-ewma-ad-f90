program demo_ewma_ad
  use iso_fortran_env, only: real64, output_unit, error_unit
  use ewma_ad
  implicit none

  type(ewma_ad_params) :: cfg
  type(ewma_ad_state)  :: st
  type(ewma_ad_stats)  :: stats

  integer, parameter :: n_total = 1000
  integer, parameter :: n_scenarios = 4
  real(real64), allocatable :: x_data(:), z_scores(:)
  logical, allocatable :: flags(:)
  
  real(real64) :: x, z, noise, shift_value
  logical :: flag
  integer :: t, n_flags, scenario, seed_value
  character(len=100) :: output_file
  character(len=20) :: scenario_name

  ! Initialize random seed for reproducible results
  seed_value = 12345
  call initialize_rng(seed_value)

  ! Test different scenarios
  do scenario = 1, n_scenarios
     select case (scenario)
     case (1)
        scenario_name = "normal_operation"
        call setup_normal_config(cfg)
     case (2)
        scenario_name = "robust_method"
        call setup_robust_config(cfg)
     case (3)
        scenario_name = "welford_method"
        call setup_welford_config(cfg)
     case (4)
        scenario_name = "adaptive_threshold"
        call setup_adaptive_config(cfg)
     end select

     ! Validate configuration
     if (.not. validate_params(cfg)) then
        write(error_unit, '(a,a)') 'Invalid configuration for scenario: ', trim(scenario_name)
        cycle
     end if

     write(output_unit, '(a,a)') 'Running scenario: ', trim(scenario_name)
     
     ! Initialize detector
     call init(st, cfg)

     ! Allocate arrays
     allocate(x_data(n_total), z_scores(n_total), flags(n_total))
     
     n_flags = 0

     ! Generate synthetic time series with different phases
     do t = 1, n_total
        x = generate_synthetic_data(t, n_total)
        
        ! Update detector
        call update(st, x, z, flag)
        
        ! Store results
        x_data(t) = x
        z_scores(t) = z
        flags(t) = flag
        
        if (flag) n_flags = n_flags + 1
     end do

     ! Get final statistics
     stats = get_statistics(st)
     
     ! Report results
     call report_results(scenario_name, stats, n_flags)
     
     ! Save detailed results to file
     write(output_file, '(a,a,a)') 'results_', trim(scenario_name), '.csv'
     call save_results(output_file, x_data, z_scores, flags)
     
     ! Cleanup
     deallocate(x_data, z_scores, flags)
     call reset(st)
  end do

contains

  !> Initialize random number generator with seed
  subroutine initialize_rng(seed)
    integer, intent(in) :: seed
    integer, allocatable :: seed_array(:)
    integer :: seed_size
    
    call random_seed(size=seed_size)
    allocate(seed_array(seed_size))
    seed_array = seed
    call random_seed(put=seed_array)
    deallocate(seed_array)
  end subroutine initialize_rng

  !> Configuration for normal operation scenario
  subroutine setup_normal_config(cfg)
    type(ewma_ad_params), intent(out) :: cfg
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_CLASSICAL
    cfg%huber_k = 0.0d0  ! Disabled
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 30
    cfg%adaptive_threshold = .false.
    cfg%sigma_floor = 1.0d-8
    cfg%debias_var = .true.
    cfg%outlier_quantile = 0.95d0
  end subroutine setup_normal_config

  !> Configuration for robust method scenario
  subroutine setup_robust_config(cfg)
    type(ewma_ad_params), intent(out) :: cfg
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%huber_k = 2.5d0  ! Enable Huber clipping
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 30
    cfg%adaptive_threshold = .false.
    cfg%sigma_floor = 1.0d-8
    cfg%debias_var = .true.
    cfg%outlier_quantile = 0.95d0
  end subroutine setup_robust_config

  !> Configuration for Welford method scenario
  subroutine setup_welford_config(cfg)
    type(ewma_ad_params), intent(out) :: cfg
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_WELFORD
    cfg%huber_k = 0.0d0
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 30
    cfg%adaptive_threshold = .false.
    cfg%sigma_floor = 1.0d-8
    cfg%debias_var = .true.
    cfg%outlier_quantile = 0.95d0
  end subroutine setup_welford_config

  !> Configuration for adaptive threshold scenario
  subroutine setup_adaptive_config(cfg)
    type(ewma_ad_params), intent(out) :: cfg
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%huber_k = 2.5d0
    cfg%z_threshold = 3.0d0  ! Initial threshold
    cfg%warmup_min = 50
    cfg%adaptive_threshold = .true.  ! Enable adaptive thresholding
    cfg%sigma_floor = 1.0d-8
    cfg%debias_var = .true.
    cfg%outlier_quantile = 0.95d0
  end subroutine setup_adaptive_config

  !> Generate synthetic time series data with different phases
  function generate_synthetic_data(t, n_total) result(x)
    integer, intent(in) :: t, n_total
    real(real64) :: x
    
    real(real64) :: base_signal, noise, outlier_prob
    real(real64) :: phase1_end, phase2_end, phase3_end
    
    ! Define phase boundaries
    phase1_end = real(n_total, real64) * 0.3d0  ! Normal operation
    phase2_end = real(n_total, real64) * 0.6d0  ! Mean shift
    phase3_end = real(n_total, real64) * 0.8d0  ! Variance change
    
    ! Generate base signal with different characteristics in each phase
    if (t <= int(phase1_end)) then
       ! Phase 1: Normal operation N(0,1)
       call random_normal(noise)
       base_signal = noise
       outlier_prob = 0.02d0  ! 2% outlier rate
       
    else if (t <= int(phase2_end)) then
       ! Phase 2: Mean shift to +2.0
       call random_normal(noise)
       base_signal = 2.0d0 + noise
       outlier_prob = 0.02d0
       
    else if (t <= int(phase3_end)) then
       ! Phase 3: Return to zero mean but higher variance
       call random_normal(noise)
       base_signal = 2.0d0 * noise  ! Doubled variance
       outlier_prob = 0.05d0  % Increased outlier rate
       
    else
       ! Phase 4: Seasonal pattern with trend
       call random_normal(noise)
       base_signal = 0.5d0 * sin(2.0d0 * acos(-1.0d0) * real(t, real64) / 50.0d0) + &
                     0.01d0 * real(t - int(phase3_end), real64) + noise
       outlier_prob = 0.03d0
    end if
    
    ! Add occasional outliers
    call random_number(noise)
    if (noise < outlier_prob) then
       call random_number(noise)
       if (noise < 0.5d0) then
          base_signal = base_signal + 8.0d0  ! Positive outlier
       else
          base_signal = base_signal - 6.0d0  ! Negative outlier
       end if
    end if
    
    x = base_signal
  end function generate_synthetic_data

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

  !> Report results summary
  subroutine report_results(scenario_name, stats, n_flags)
    character(len=*), intent(in) :: scenario_name
    type(ewma_ad_stats), intent(in) :: stats
    integer, intent(in) :: n_flags
    
    write(output_unit, '(a)') repeat('-', 60)
    write(output_unit, '(a,a)') 'Scenario: ', trim(scenario_name)
    write(output_unit, '(a)') repeat('-', 60)
    write(output_unit, '(a,i0)') 'Total samples processed: ', stats%n_processed
    write(output_unit, '(a,i0)') 'Total anomalies detected: ', stats%n_anomalies
    write(output_unit, '(a,f8.4)') 'Anomaly rate: ', &
         real(stats%n_anomalies, real64) / real(max(stats%n_processed, 1), real64) * 100.0d0
    write(output_unit, '(a,f12.6)') 'Final mean estimate: ', stats%mean_value
    write(output_unit, '(a,f12.6)') 'Final scale estimate: ', stats%scale_value
    write(output_unit, '(a,f12.6)') 'Data range: [', stats%min_value, ', ', stats%max_value, ']'
    write(output_unit, '(a)') ''
  end subroutine report_results

  !> Save detailed results to CSV file
  subroutine save_results(filename, x_data, z_scores, flags)
    character(len=*), intent(in) :: filename
    real(real64), intent(in) :: x_data(:), z_scores(:)
    logical, intent(in) :: flags(:)
    
    integer :: unit_num, i, n
    integer :: iostat
    
    n = size(x_data)
    
    ! Open file for writing
    open(newunit=unit_num, file=trim(filename), action='write', &
         status='replace', iostat=iostat)
    
    if (iostat /= 0) then
       write(error_unit, '(a,a)') 'Error opening file: ', trim(filename)
       return
    end if
    
    ! Write header
    write(unit_num, '(a)') 'timestep,value,zscore,anomaly'
    
    ! Write data
    do i = 1, n
       write(unit_num, '(i0,3(a,f15.8),a,l1)') i, ',', x_data(i), ',', z_scores(i), ',', flags(i)
    end do
    
    close(unit_num)
    write(output_unit, '(a,a)') 'Results saved to: ', trim(filename)
  end subroutine save_results

end program demo_ewma_ad
