program test_basic
use iso_fortran_env, only: real64
use ewma_ad
implicit none


type(ewma_ad_params) :: cfg
type(ewma_ad_state) :: st
real(real64) :: z
logical :: flag
integer :: i
integer :: failures


failures = 0


cfg%alpha_mean = 0.2d0
cfg%beta_scale = 0.2d0
cfg%use_robust = .true.
cfg%huber_k = 0.0d0
cfg%z_threshold = 3.0d0
cfg%warmup_min = 5
cfg%sigma_floor = 1.0d-8


call init(st, cfg)


! Feed constant sequence — expect no flags after warmup
do i=1,50
call update(st, 0.0d0, z, flag)
if (i > cfg%warmup_min .and. flag) failures = failures + 1
end do


! Inject a big jump — should flag soon after warmup
do i=1,20
call update(st, 10.0d0, z, flag)
end do
if (.not. st%is_anomaly()) then
failures = failures + 1
end if


if (failures /= 0) then
print *, 'TEST FAILURES =', failures
stop 1
else
print *, 'ALL TESTS PASSED'
end if
end program test_basic
