program test_performance
  use iso_fortran_env, only: real64, int64, output_unit
  use ewma_ad
  implicit none

  integer, parameter :: N_WARMUP = 1000
  integer, parameter :: N_MEASURE = 1000000
  integer, parameter :: N_BATCH = 10000
  
  real(real64) :: start_time, end_time, throughput
  integer :: i, method
  logical :: success = .true.

  write(output_unit, '(a)') '================================='
  write(output_unit, '(a)') 'PERFORMANCE BENCHMARK SUITE'
  write(output_unit, '(a)') '================================='

  ! Test all variance methods
  do method = 1, 3
     call benchmark_variance_method(method)
  end do

  ! Test batch processing
  call benchmark_batch_processing()

  ! Memory usage test
  call benchmark_memory_usage()

  ! Scaling test
  call benchmark_scaling()

  write(output_unit, '(a)') ''
  if (success) then
     write(output_unit, '(a)') 'All performance benchmarks completed successfully!'
     stop 0
  else
     write(output_unit, '(a)') 'Some performance benchmarks failed!'
     stop 1
  end if

contains

  !> Benchmark different variance methods
  subroutine benchmark_variance_method(method_id)
    integer, intent(in) :: method_id
    
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: detector
    real(real64) :: x, z, total_time
    logical :: flag
    integer :: i
    character(len=20) :: method_name

    ! Setup configuration
    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = method_id
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 10
    cfg%huber_k = 0.0d0

    select case (method_id)
    case (VAR_METHOD_CLASSICAL)
       method_name = "Classical EWMA"
    case (VAR_METHOD_ROBUST)
       method_name = "Robust MAD"
    case (VAR_METHOD_WELFORD)
       method_name = "Welford"
    case default
       method_name = "Unknown"
    end select

    call init(detector, cfg)

    ! Warmup
    do i = 1, N_WARMUP
       call random_number(x)
       call update(detector, x, z, flag)
    end do

    ! Measure performance
    call cpu_time(start_time)
    
    do i = 1, N_MEASURE
       call random_number(x)
       call update(detector, x, z, flag)
    end do
    
    call cpu_time(end_time)
    
    total_time = end_time - start_time
    throughput = real(N_MEASURE, real64) / total_time

    write(output_unit, '(a,a,a,f12.0,a)') &
         'Method: ', trim(method_name), ' - Throughput: ', throughput, ' obs/sec'
    
    ! Performance regression test - Fixed comment syntax
    if (throughput < 100000.0_real64) then  ! Expect at least 100K obs/sec
       write(output_unit, '(a,a)') 'WARNING: Low performance for ', trim(method_name)
       success = .false.
    end if
  end subroutine benchmark_variance_method

  !> Benchmark batch processing efficiency
  subroutine benchmark_batch_processing()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: detector1, detector2
    real(real64) :: x_batch(N_BATCH), z_batch(N_BATCH)
    logical :: flags_batch(N_BATCH)
    real(real64) :: x, z, batch_time, individual_time, speedup
    logical :: flag
    integer :: i, j, n_batches  ! Fixed: Added missing variable j

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Batch Processing Benchmark:'

    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_CLASSICAL
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 10

    n_batches = N_MEASURE / N_BATCH

    ! Generate test data
    do i = 1, N_BATCH
       call random_number(x_batch(i))
    end do

    ! Test batch processing
    call init(detector1, cfg)
    call cpu_time(start_time)
    
    do i = 1, n_batches
       call update_batch(detector1, x_batch, z_batch, flags_batch)
    end do
    
    call cpu_time(end_time)
    batch_time = end_time - start_time

    ! Test individual processing
    call init(detector2, cfg)
    call cpu_time(start_time)
    
    do i = 1, n_batches
       do j = 1, N_BATCH
          call update(detector2, x_batch(j), z, flag)
       end do
    end do
    
    call cpu_time(end_time)
    individual_time = end_time - start_time

    speedup = individual_time / batch_time

    write(output_unit, '(a,f8.2,a)') '  Batch processing speedup: ', speedup, 'x'
    write(output_unit, '(a,f12.0,a)') '  Batch throughput: ', &
         real(N_MEASURE, real64) / batch_time, ' obs/sec'
    
    if (speedup < 1.1_real64) then
       write(output_unit, '(a)') '  WARNING: Batch processing not significantly faster'
    end if
  end subroutine benchmark_batch_processing

  !> Benchmark memory usage characteristics
  subroutine benchmark_memory_usage()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state), allocatable :: detectors(:)
    integer, parameter :: N_DETECTORS = 10000
    integer :: i
    real(real64) :: memory_per_detector

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Memory Usage Benchmark:'

    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_ROBUST
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 20

    allocate(detectors(N_DETECTORS))

    ! Initialize many detectors
    do i = 1, N_DETECTORS
       call init(detectors(i), cfg)
    end do

    ! Estimate memory usage (very rough estimate)
    memory_per_detector = storage_size(detectors(1)) / 8.0_real64  ! Convert bits to bytes

    write(output_unit, '(a,f8.1,a)') '  Estimated memory per detector: ', &
         memory_per_detector, ' bytes'
    write(output_unit, '(a,i0,a,f8.1,a)') '  Memory for ', N_DETECTORS, ' detectors: ', &
         memory_per_detector * N_DETECTORS / 1024.0_real64, ' KB'

    deallocate(detectors)
    
    if (memory_per_detector > 1000.0_real64) then  ! Expect < 1KB per detector
       write(output_unit, '(a)') '  WARNING: High memory usage per detector'
    end if
  end subroutine benchmark_memory_usage

  !> Test scaling with different problem sizes
  subroutine benchmark_scaling()
    type(ewma_ad_params) :: cfg
    type(ewma_ad_state) :: detector
    integer, parameter :: SIZES(5) = [1000, 10000, 100000, 1000000, 10000000]
    real(real64) :: x, z, total_time, throughput
    logical :: flag
    integer :: i, j, n

    write(output_unit, '(a)') ''
    write(output_unit, '(a)') 'Scaling Benchmark:'

    cfg%alpha_mean = 0.05d0
    cfg%beta_scale = 0.10d0
    cfg%var_method = VAR_METHOD_CLASSICAL  ! Fastest method
    cfg%z_threshold = 3.0d0
    cfg%warmup_min = 10

    do i = 1, size(SIZES)
       n = SIZES(i)
       call init(detector, cfg)

       call cpu_time(start_time)
       
       do j = 1, n
          call random_number(x)
          call update(detector, x, z, flag)
       end do
       
       call cpu_time(end_time)
       
       total_time = end_time - start_time
       throughput = real(n, real64) / total_time

       write(output_unit, '(a,i10,a,f12.0,a,f8.3,a)') &
            '  N=', n, ' - Throughput: ', throughput, ' obs/sec (', &
            total_time * 1000.0_real64, ' ms total)'
    end do

    write(output_unit, '(a)') '  Note: Throughput should remain approximately constant'
  end subroutine benchmark_scaling

end program test_performance
