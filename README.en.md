# PianoMax v1.0.0-beta.11

Local test build for Xiaomi Pad 8 Pro (piano), versionCode 12. No physical-device performance or safety validation. See [risk notice](DISCLAIMER.en.md) and [license](LICENSE).

Fresh installs use Balanced. Extreme uses staged thermal backoff. Overdrive requests the original peak CPU floors and caps of 3.5328 and 4.320 GHz, GPU level 0 at both ends, and DDR / LLCC targets of 4761 / 1211 MHz. It keeps checking requests until the profile changes, the module is switched off, or an emergency requires restoration. There is no timed boost window. The on-screen comparison shows policy settings separately from instantaneous clock readings.

Overdrive changes thermal tables and other system controls. Actual clocks depend on device constraints. Excess heat, charging changes and hardware damage are possible. Restore the previous version before upgrading. If restoration is incomplete, preserve the backups and do not install over it. Only the module ZIP is installable.

Use Node 24 and run `node build.mjs` in the source root. See [the Chinese guide](README.md) for the offline test commands. Update metadata is a template for future publication.
