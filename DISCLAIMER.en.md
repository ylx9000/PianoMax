# Disclaimer and Risk Notice

> [!CAUTION]
> **Read this document in full before installing or using PianoMax.** By downloading, flashing, enabling, or modifying this module, you confirm that you have full legal capacity and that you understand and voluntarily accept all terms and risks below. If you do not agree with any term, stop downloading, installing, or using this module immediately.
>
> **Overdrive risk**　Beta 14 starts on Balanced for new installs. Overdrive continuously requests peak CPU, GPU and bus clocks. Stock thermal management and module protection cannot eliminate the risks of sustained high loads.

## 1. What This Module Modifies

1. **Clocks and scheduling**　PianoMax uses KernelSU to adjust CPU, GPU, bus, scheduler and idle parameters. Overdrive also requests high refresh rates, restricts deep idle and attempts to suppress Joyose. Actual behaviour depends on the kernel and ROM.
2. **Thermals and recovery**　Stock thermal policy stays active. By default, requests are released at 95 °C on CPU or GPU, 90 °C on DDR or 55 °C on auxiliary sensors. High clocks can return automatically after cooldown. Sampling has latency and the case may be hotter than a sensor suggests. Upgrades may restore scene files and settings modified by earlier versions.
3. **Diagnostics and privacy**　Reports can include firmware, processes, modules, device state and system logs. Filtering only removes some identifiers. Exports and email drafts may leave private storage. Review all content before sharing.

## 2. Foreseeable Physical, Hardware, and Data Risks

Sustained workloads increase power and heat. External cooling cannot guarantee safe component temperatures.

1. **Personal burn and low-temperature burn risk**: Under sustained load, the frame, backplate, and display can rise well above stock design limits and cause skin burns. Do not hold bare metal/glass against skin for extended periods, do not place the device on the body, bedding, or flammable materials, and keep it away from children.
2. **Accelerated battery degradation, swelling, and thermal runaway risk**: Combined high power draw and high temperature accelerate lithium-ion battery ageing and can cause reduced capacity, power instability, battery swelling, or thermal runaway in extreme cases. **Do not run Overdrive under heavy load while charging.** Do not use non-stock chargers or operate under heavy load inside closed cases, bedding, hot cars, or direct sunlight.
3. **Hardware damage**　Sustained heat can permanently damage the SoC, power circuitry, memory or mainboard.
4. **Voided warranty, system instability, and data loss risk**: Unlocking the bootloader, installing KernelSU, and altering system parameters, thermal tables, or refresh rates may void the manufacturer warranty and can cause stutter, random reboots, app crashes, loss of unsaved data, or boot failure. Unexpected power loss may leave module state files out of sync with live device state.

## 3. Scope and Verification Status

- **Device restriction**: Only the Xiaomi Pad 8 Pro (`piano` / `SM8750P` / KernelSU) is supported. Do not bypass checks to flash on other devices.
- **On-device validation**　Beta 14 was tested with simulated nodes and desktop Chromium. Previous firmware tests do not guarantee current compatibility. Sustained temperatures, frame rates, attachments and reboot recovery require device testing.

## 4. No Warranty and Limitation of Liability

1. **Provided AS-IS**: This project is distributed free of charge for non-commercial use under [LICENSE](LICENSE) (PolyForm Noncommercial License 1.0.0), on an **"AS-IS"** and **"AS-AVAILABLE"** basis. The author and contributors make no express or implied warranties regarding merchantability, fitness for a particular purpose, safety, stability, compatibility, or absence of defects.
2. **Limitation of liability**: To the maximum extent permitted by applicable law, the author and contributors shall not be liable for any direct, indirect, incidental, special, punitive, or consequential damages arising from downloading, installing, using, modifying, misusing, combining with conflicting modules, or being unable to use this module, including but not limited to hardware damage, battery failure, personal burns, data loss, voided warranty, downtime, or third-party claims.
3. **Sole user responsibility**: All flashing decisions, tuning choices, cooling provisions, and resulting consequences rest solely with the user. Any third-party repackaging, modification, redistribution, or commercial bundling is unrelated to the original author and carries no warranty or support from the author.

## 5. Risk Reduction and Recovery Steps

Use Balanced for daily tasks. Back up important data, allow ventilation and disconnect charging before heavy use. Avoid overlapping performance, scheduler and thermal modules.

1. If you see display corruption, overheating, abnormal drain or reboots, stop the workload and unplug charging. When stable, turn off the module and check for `restore_done` and `off_done`.
2. An interrupted boot or apply schedules recovery with the module off. If Android cannot boot, use KernelSU safe mode to disable the module. Disabling alone does not verify restoration.
3. If restoration fails, preserve the original module, logs and `/data/adb/.pianomax/`. Do not discard backups or copy thermal files across firmware builds. Stop using the device and seek professional repair in case of swelling, unusual smells or persistent overheating.
