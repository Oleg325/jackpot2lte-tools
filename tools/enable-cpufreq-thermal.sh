#!/bin/bash
# Enable CPU DVFS through ACPM + read-only TMU thermal throttling in ~/linux.
# Usage (inside WSL distro jackpot2lte): bash /mnt/c/jackpot2lte/tools/enable-cpufreq-thermal.sh
set -eo pipefail
cd ~/linux
S=scripts/config
for o in PM MAILBOX EXYNOS_MBOX EXYNOS_ACPM_PROTOCOL EXYNOS_ACPM_CLK \
         CPU_FREQ CPU_FREQ_STAT CPU_FREQ_DEFAULT_GOV_SCHEDUTIL \
         CPU_FREQ_GOV_SCHEDUTIL CPU_FREQ_GOV_PERFORMANCE CPU_FREQ_GOV_POWERSAVE \
         CPUFREQ_DT CPUFREQ_DT_PLATDEV ENERGY_MODEL SCHED_MC \
         THERMAL THERMAL_OF THERMAL_GOV_STEP_WISE THERMAL_DEFAULT_GOV_STEP_WISE \
         CPU_THERMAL CPU_FREQ_THERMAL EXYNOS7885_THERMAL; do
  $S --enable "$o"
done
$S --disable EXYNOS_THERMAL || true
$S --disable EXYNOS_ACPM_THERMAL || true
make ARCH=arm64 olddefconfig
echo "=== cpufreq/thermal config ==="
grep -E '^CONFIG_(PM=|MAILBOX=|EXYNOS_MBOX=|EXYNOS_ACPM_PROTOCOL=|EXYNOS_ACPM_CLK=|CPU_FREQ=|CPUFREQ_DT=|CPUFREQ_DT_PLATDEV=|ENERGY_MODEL=|SCHED_MC=|THERMAL=|THERMAL_OF=|CPU_THERMAL=|CPU_FREQ_THERMAL=|EXYNOS7885_THERMAL=)' .config
