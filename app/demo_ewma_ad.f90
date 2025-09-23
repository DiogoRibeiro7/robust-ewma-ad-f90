program demo_ewma_ad
  use iso_fortran_env, only: real64
  use ewma_ad
  implicit none

  type(ewma_ad_params) :: cfg
  type(ewma_ad_state)  :: st

  integer, parameter :: n = 600
  real(real64)       :: x
  real(real64)       :: z
  logical            :: flag
  integer            :: t, n_flags
  real(real64)       :: mu, noise, shift

  !---------------------------
  ! Configure the detector
  !---------------------------
  cfg%alpha_mean  = 0.05d0         ! smooth mean for noisy streams
  cfg%beta_scale  = 0.10d0         ! slightly faster scale tracking
  cfg%use_robust  = .true.         ! robust MAD-style variance
  cfg%huber_k     = 2.5d0          ! moderate Huber clipping
  cfg%z_threshold = 3.0d0          ! 3-sigma rule
  cfg%warmup_min  = 30
  cfg%sigma_floor = 1.0d-8

  call init(st, cfg)

  n_flags = 0

  print '(a)', '# t, x, mean, sigma, z, flag'

  do t = 1, n
     ! Synthetic signal:
     !   - baseline N(0,1)
     !   - mean shifts by +2.0 after t=300
     !   - occasional large outliers
     mu    = merge(0.0d0, 2.0d0, t <= 300)
     call randn(noise)                  ! standard normal
     x = mu + noise

     ! Inject sparse outliers
     if (mod(t, 77) == 0) x = x + 10.0d0
     if (mod(t,123) == 0) x = x - 8.0d0

     ! Update detector
     call update(st, x, z, flag)

     ! Derive current sigma for printing (robust vs classical)
     if (st%cfg%use_robust) then
        shift = max(1.4826d0 * st%mad_ewma, st%cfg%sigma_floor)
     else
        shift = sqrt(max(st%var_ewma, st%cfg%sigma_floor**2))
     end if

     if (flag) n_flags = n_flags + 1

     write(*,'(i6,1x,f10.5,1x,f10.5,1x,f10.5,1x,f9.4,1x,l1)') t, x, st%mean, shift, z, flag
  end do

  print '(a,i0)', '# total flags: ', n_flags

contains
  ! Simple Box–Muller normal RNG using Fortran's uniform RNG.
  subroutine randn(z)
    real(real64), intent(out) :: z
    real(real64) :: u1, u2
    call random_number(u1)
    call random_number(u2)
    if (u1 <= 1.0d-12) u1 = 1.0d-12
    z = sqrt(-2.0d0*log(u1)) * cos(2.0d0*acos(-1.0d0)*u2)
  end subroutine randn

end program demo_ewma_ad
