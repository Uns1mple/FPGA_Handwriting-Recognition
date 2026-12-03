# Mainline maintenance

- Maintain this checkout on the GitHub main branch. For every completed project change, update the affected guide, validate, commit the intended files, push to origin/main and compare the local and remote commit IDs. Preserve remote history.
- Edit sources.list when adding/removing design inputs. Vivado and XSim consume this same list. Use Vivado 2022.2 in-process synthesis and implementation.
- Retain the 7084 LCD ID/IOBUF startup, 25 MHz pixel clock, T9 UART, GPIO12 input without pull-up, 47 ILA probes, SPI MISO 80 ns budget and setup 8/hold 7. READY gates only transaction start; retain fixed length, CRC and diagnostics.
- Publish a frame only after its result has been written to the corresponding bank; change banks at the LCD frame boundary.
- Keep prebuilt/ and evidence/baseline/ paired with the hardware record. Run newly built images from output/. Promote artifacts only with verified hashes, timing and board evidence.
- XSim requires TEST_PASS from the testbench plus the output-image comparison. Distinguish archived evidence, new simulation, implementation and board measurements.
