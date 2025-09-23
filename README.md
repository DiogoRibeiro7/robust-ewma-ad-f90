# robust-ewma-ad-f90

[![CI](https://github.com/<your-org-or-user>/robust-ewma-ad-f90/actions/workflows/ci.yml/badge.svg)](https://github.com/<your-org-or-user>/robust-ewma-ad-f90/actions/workflows/ci.yml)
[![PR Title Check](https://github.com/<your-org-or-user>/robust-ewma-ad-f90/actions/workflows/pr_title_check.yml/badge.svg)](https://github.com/<your-org-or-user>/robust-ewma-ad-f90/actions/workflows/pr_title_check.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![CITATION.cff](https://img.shields.io/badge/cite-CITATION.cff-blue)](CITATION.cff)

Streaming **EWMA anomaly detection** in modern Fortran (2008) with **robust online variance** (MAD-like) and optional **Huber clipping**.
Designed for real-time monitoring of sensor data, time series, and other streaming signals.

---

## ✨ Features

* **EWMA mean** with configurable smoothing (`alpha_mean`)
* **Two scale estimators**:

  * **Robust**: EWMA of `|residual|` (MAD proxy), σ ≈ 1.4826 × MAD
  * **Classical**: EWMA of squared residuals with optional de-biasing
* **Optional Huber clipping** to prevent variance explosion from outliers
* **Z-score anomaly detection** with thresholding
* **Warm-up gating** before anomalies can be flagged
* **Pure Fortran 2008**, no external dependencies
* **CMake build system**, with demo and tests included
* **CI-ready** (GitHub Actions workflows provided)

---

## 📦 Installation

### Prerequisites

* Fortran compiler (e.g., `gfortran >= 9`)
* CMake >= 3.18

### Build

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel
```

---

## 🚀 Usage

### Run the demo

```bash
./build/demo | head
```

Example output:

```
# t, x, mean, sigma, z, flag
     1   0.14592   0.14592   0.00000   0.0000 F
     2   0.37284   0.21288   0.12345   1.2999 F
...
```

### API example

```fortran
use ewma_ad
use iso_fortran_env, only: real64

type(ewma_ad_params) :: cfg
type(ewma_ad_state)  :: st
real(real64) :: z
logical :: flag

! Configure detector
cfg%alpha_mean  = 0.05d0
cfg%beta_scale  = 0.10d0
cfg%use_robust  = .true.
cfg%huber_k     = 2.5d0
cfg%z_threshold = 3.0d0
cfg%warmup_min  = 30

! Initialize
call init(st, cfg)

! Update with new data point
call update(st, 1.23d0, z, flag)

if (flag) print *, "Anomaly detected at z =", z
```

---

## 🧪 Testing

Run unit tests with:

```bash
ctest --test-dir build --output-on-failure
```

---

## 📚 References

This implementation was inspired by recent work (2017–2022) in **Technometrics** and **Statistica Sinica** on:

* Robust process monitoring
* Online EWMA variance tracking
* Anomaly detection with MAD-like variance estimators

**Key reference:**
Y. Chen, et al. (2017–2022). *Robust EWMA monitoring schemes for online anomaly detection*. Published in **Technometrics** and **Statistica Sinica**.

---

## 🤝 Contributing

Contributions are welcome! Please see [CONTRIBUTING.md](CONTRIBUTING.md) and our [Code of Conduct](CODE_OF_CONDUCT.md).

---

## 📜 License

MIT License © 2025 [Diogo Ribeiro](https://orcid.org/0009-0001-2022-7072)
See [LICENSE](LICENSE) for details.
