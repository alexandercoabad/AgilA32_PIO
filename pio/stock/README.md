# Stock Raspberry Pi example programs (verbatim)

These five files are copies of the programs in Raspberry Pi's `pico-examples` repository, **not edited in any way**
(including the `.pio_version 0` line and the `% c-sdk { ... %}` C blocks). They are BSD-3-Clause, see `NOTICE.md`.

- Source: https://github.com/raspberrypi/pico-examples, commit `0d62f75bafc2c8120d3276c3343d1a9195e909e9`, folder `pio/`
- Assembled with the official `pioasm` from https://github.com/raspberrypi/pico-sdk, commit `079c6f39023649b154152db30f1d781e884879bc`
  (`tools/build_pioasm.sh` builds it), checked against `tools/pioasm.py` by `tools/pioasm_crosscheck.py`, and run on `pio.v` by
  `test/test_pio_stock.py`.

| File here | pico-examples path | sha256 |
|---|---|---|
| `uart_tx.pio` | `pio/uart_tx/uart_tx.pio` | `7463c0e5310e54dac82a2edecfb07e6f44f05d8801a4d7cea619a621c96be62a` |
| `uart_rx.pio` | `pio/uart_rx/uart_rx.pio` | `10cb07243dfc86a9fe42aef2e6d805e9dd7b7395b6c7afba90048190cf522950` |
| `spi.pio` | `pio/spi/spi.pio` | `b6407e9daf6b3f7efbae0a37b18989c91d5435ade66f8093d1e5074f0f053777` |
| `i2c.pio` | `pio/i2c/i2c.pio` | `430190b7b32f9822c5b6a36133752349ee4d32bc0a93d181f2b54f3865923021` |
| `ws2812.pio` | `pio/ws2812/ws2812.pio` | `029bcdec8eef5bfcb93410381cb52cfab2d6556450f57beb18ab2cd216abd24b` |
