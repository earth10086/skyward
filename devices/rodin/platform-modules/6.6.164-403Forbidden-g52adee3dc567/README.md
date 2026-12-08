# Platform modules for 6.6.164-403Forbidden-g52adee3dc567

Place the matching kernel modules here:

- `lib/modules/mitee.ko`
- `lib/modules/teeperf.ko`
- `lib/modules/ffa_v11.ko`

These must be built for the exact kernel that will boot the recovery
(`Linux version 6.6.164-403Forbidden-g52adee3dc567`).

The AnyKernel3 zip for this kernel does **not** include modules, so you must
obtain them from the corresponding full kernel build or from the currently
installed system/vendor_dlkm/vendor_boot partitions.
