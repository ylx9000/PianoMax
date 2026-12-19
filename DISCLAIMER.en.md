# Disclaimer

**Read this in full before flashing PianoMax. Installing it means you understand and accept everything below.**

## What it does

PianoMax is a frequency scaling module for KernelSU on the Xiaomi Pad 8 Pro (codename piano, model 25091RP04C, SoC SM8750P).

Each preset sets CPU / GPU caps and DDR / LLCC targets. A fresh install starts on Balanced with kernel thermal control. On the supported build, Performance and Extreme also replace `thermal-normal.conf` and disable the kernel governors for selected compute zones. The running `mi_thermald` service now reads a different table.

Temperature spoofing has four tiers (Off / Lock only / Normal / Max) and defaults to Off. Even Lock only changes the thermal status reported to apps. Normal and Max also fix some sensor readings at 25 °C. The guard keeps separate CPU and GPU inputs, but other processes can still see the emulated values. See the README section on temperature spoofing.

## What that means

Stock thermal control lowers clock speeds as the chip heats up. With a different table or some kernel governors disabled, a workload that would normally throttle can keep running at high clocks.

Three direct consequences:

1. **Surface temperatures will be noticeably higher.** Under sustained load the frame and back can become uncomfortable to hold.
2. **Power draw rises significantly.** Battery life shrinks, and a non-stock charger may not keep up, which shows up as repeated charge interruptions or stutter.
3. **There is a hardware risk in extreme cases.** Long-term operation at high temperature and power accelerates battery ageing and can, in principle, permanently damage the SoC or its power delivery.

The module has two tripwires (90–105 °C for silicon and 50–75 °C for skin, depending on the preset). The guard steps down at either threshold and attempts to restore recorded values if the device overheats severely. This is **software protection**. A hang, kernel panic, dead guard or inaccurate sensor can prevent it from acting in time.

## What is not covered

**Stability.** Earlier measurements came from one Xiaomi Pad 8 Pro running HyperOS 3 (`OS3.0.309.0.WPYCNXM`). Tests for `beta.9` used simulated nodes and a mock WebUI bridge. This build has yet to be tested on the tablet. A matching firmware version alone cannot guarantee stability.

**Data and system state.** The module changes system-level scheduler and memory parameters. A crash under these settings can lose unsaved data, and a power cut can leave the module's own state files out of step with the device.

**Hardware already damaged.** Restoration of recorded settings is provided (`tune.sh restore` and the uninstall script), but a restore only puts parameters back. It does not repair hardware that heat has already damaged.

## Situations this is not recommended for

- Sustained full load while charging (heat and current at the same time)
- Environments with poor cooling (bedding, a car, direct sun, sealed cases)
- Critical workloads on a device you cannot afford to lose
- Use on a device whose fastboot / recovery procedure you do not know

## Recovery

1. **Boot loop:** create an empty file named `disable` inside `/data/adb/modules/pianomax/` from recovery or `adb shell`. KernelSU skips the module on the next boot.
2. **KernelSU module page reachable:** disable it there.
3. **No system access at all:** flash the stock `init_boot` image in fastboot to remove KernelSU and all modules.
4. **Recovery available:** delete `/data/adb/modules/pianomax`.

If Android still runs, switch the module off in the WebUI and check that it restored your settings. Disabling or deleting the module can skip restoration. If you see `restore_failed` in the log, keep the backups under `/data/adb/.pianomax/` and check which item failed before retrying.

## Liability

This software is provided "as is", without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose and noninfringement.

**In no event shall the authors or copyright holders be liable for any claim, damages or other liability**, whether in an action of contract, tort or otherwise, arising from, out of or in connection with the software or the use or other dealings in the software.

In short: this software was installed by choice on a personally owned device. Overheating, stuttering, battery drain, reboots or permanent damage after installation are the user's responsibility. The author accepts no liability.

## License

This project uses the [PolyForm Noncommercial License 1.0.0](LICENSE). Free for non-commercial use; commercial use requires separate written permission.
