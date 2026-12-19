## MODIFIED Requirements

### Requirement: each download read is bounded by a timeout

While a read runs, `download` SHALL read the file's allocated blocks (`stat -f %b`, metadata only) once a second, and after each one-second pause it SHALL check that the read is still running and SHALL skip that sample when the read has ended, so a read that ends during a pause is not sampled again. The check and the sample are two steps, so a read that ends between them is still sampled once; the stop line of a stopped read reads the blocks after the read has ended, and the `still_online_only_allocated_bytes` sum after each read has ended or could not be stopped, by design. It SHALL stop a read that has not finished (TERM, then KILL after a bounded wait) when `DROPBOX_FIX_READ_WAIT` seconds have passed since the later of the read's start and the last time the file's allocated blocks grew, or when `DROPBOX_FIX_READ_MAX` seconds have passed since the read's start, whichever comes first; when both have passed by the same check (which a slow `stat` can cause), the stop SHALL count as the one whose time came first on the shell's clock, and as no growth when both came in the same second; a `%b` that is not a whole number counts as no growth, so a read whose file never grows is stopped after `DROPBOX_FIX_READ_WAIT` seconds. Each of the two times SHALL be measured both as the number of one-second polls and on the shell's clock (`SECONDS`), and the read SHALL stop as soon as either measure reaches the limit (on the clock, once it has passed the limit), so a slow `stat` does not stretch a limit beyond about one second plus one `stat`. The checks run between two `stat` calls, so a `stat` that does not return delays them (MacHelpdesk/mac-dropbox#59). The clock also counts time the Mac spends asleep: after a sleep longer than `DROPBOX_FIX_READ_WAIT` seconds, a read whose blocks have not grown at the first sample after waking is stopped, and the time asleep counts toward `DROPBOX_FIX_READ_MAX` (MacHelpdesk/mac-dropbox#61). `DROPBOX_FIX_READ_MAX` SHALL default to 3600; a value that is not 1 to 5 digits (an empty value included) SHALL print the usage text and exit 64 before anything is read (leading zeros are read as decimal); a value smaller than `DROPBOX_FIX_READ_WAIT` SHALL count as `DROPBOX_FIX_READ_WAIT`. The stderr line for a stopped read SHALL be `  stopped after <n>s with no growth for <w>s (<a> of <s> bytes allocated on this Mac)` or `  stopped after <n>s at the upper limit (<a> of <s> bytes allocated on this Mac)`, where n is the seconds the read ran (the number of polls, or the clock's count when that is more than one larger), w is `DROPBOX_FIX_READ_WAIT`, a is the file's allocated bytes (`%b` times 512, 0 when it is not a whole number) and s its size. The stderr line for a read that could not be stopped SHALL be `  could not be stopped after <n>s with no growth for <w>s` or `  could not be stopped after <n>s at the upper limit`, with n and w as above. `download` SHALL count that file as still online-only for this pass, and SHALL continue with the next file unless the stop rule for consecutive timeouts applies or the read could not be stopped (then no further file is read, see the pacing requirement); a read stopped at either limit counts as a timed-out read. The read's standard output and error SHALL go to `/dev/null`, so a read left behind holds no pipe of the caller. A SIGINT, SIGTERM or SIGHUP that arrives while a read is being started SHALL be kept until the read's process id has been recorded and handled then, so that the exit cleanup always has a read to stop.

#### Scenario: a read hangs

- **WHEN** a read does not finish within `DROPBOX_FIX_READ_WAIT` seconds and the file's allocated blocks do not grow
- **THEN** that read is stopped and the remaining files are still processed

##### Example: hanging read stopped after two seconds

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` (2000 bytes) whose read never returns, `a.pdf` that becomes local when read, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `hang.pdf` is read twice, stderr has exactly two stop lines, each exactly `  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)`, the run ends within 15 seconds of wall time, `a.pdf` is downloaded, stdout contains `online_only_file=hang.pdf`, no read process is left running, and the exit code is 2

##### Example: a stopped read names the limit and the allocated bytes

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `hang.pdf` (2000 bytes) whose read never returns and which has 3 allocated blocks that do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one line `  stopped after 2s with no growth for 2s (1536 of 2000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: an upper limit that is not whole seconds is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX=10m`
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

##### Example: a signal while a read is being started

- **GIVEN** a Dropbox folder with `a.pdf` online-only, a policy of `on`, a `dd` stub that records its pid and sleeps, and a `BASH_ENV` file whose DEBUG trap sends SIGTERM to `download` right before the line that records the read's process id, once the stub is running
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the trap sent the signal, the exit code is 143, it ends within 8 seconds, no summary is printed, and no `dd` stub is still running

##### Example: a block count that is not a whole number counts as no growth

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `good.pdf` (2000 bytes, 3 allocated blocks) whose read returns and leaves it online-only, `odd.pdf` (2000 bytes) whose read never returns and whose `%b` prints `12a`, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started; `good.pdf` comes first (the scan sorts the paths by name)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr reads `good.pdf` first, has exactly one line `  stopped after 2s with no growth for 2s (0 of 2000 bytes allocated on this Mac)` and has neither `value too great` nor `syntax error`, stdout contains `still_online_only_allocated_bytes=1536` (`odd.pdf` adds 0 and the sum is kept), and the exit code is 2

##### Example: a slow stat does not stretch the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=60`, `still.pdf` whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and each of its `%b` reads three seconds (a slow `stat`; the one before the read starts does not count toward the limits), and that waits before each sample until the read of that file has started, and that counts the samples
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly one `%b` sample of `still.pdf` (one poll, not three: the clock is at four seconds, one past the wait), stderr has exactly one stop line, which starts with `  stopped after 4s with no growth for 3s`, and the exit code is 2

##### Example: a clock exactly at the wait has not passed it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=4`, `DROPBOX_FIX_READ_MAX=60`, `edge.pdf` (3000 bytes) whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds, and that waits before each sample until the read of that file has started (the first check finds the clock at four seconds and one poll, the second at eight and two)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly two `%b` samples of `edge.pdf`, stderr has exactly one stop line, which is `  stopped after 8s with no growth for 4s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: a clock one second ahead of the polls reports the polls

- **GIVEN** `DROPBOX_FIX_READ_WAIT=1`, `DROPBOX_FIX_READ_MAX=60`, `edge.pdf` (3000 bytes) whose read never returns and whose allocated blocks do not change, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample one second, and that waits before each sample until the read of that file has started (the read is stopped after one poll, with the clock at two seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which is `  stopped after 1s with no growth for 1s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: a clock two seconds ahead of the polls reports the clock

- **GIVEN** the same as the Example above but with a `%b` sample that takes two seconds (the read is stopped after one poll, with the clock at three seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which is `  stopped after 3s with no growth for 1s (0 of 3000 bytes allocated on this Mac)`, and the exit code is 2

##### Example: a read that cannot be stopped names its limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `DROPBOX_FIX_KILL_WAIT=1`, `stuck.pdf` whose read never returns, whose allocated blocks grow at its first two `%b` reads after its read starts and then stay the same, and which a `BASH_ENV` file reports as still running after TERM and KILL, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time (the read runs four seconds, not the two of the wait; stopping it takes two more)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  could not be stopped after 4s with no growth for 2s`, stdout contains `stopped=read_not_stopped`, and the exit code is 2

##### Example: leading zeros in the upper limit are decimal

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=08`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 8s at the upper limit` and no usage text, and the exit code is 2

##### Example: an empty upper limit is a usage error

- **GIVEN** a Dropbox folder with `a.pdf` online-only and `DROPBOX_FIX_READ_MAX` set to the empty string
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** the exit code is 64, stderr has the usage text, and no file is read

#### Scenario: a read makes progress

- **WHEN** a read has not finished after `DROPBOX_FIX_READ_WAIT` seconds but the file's allocated blocks keep growing
- **THEN** the read goes on until it finishes, until the blocks stop growing for `DROPBOX_FIX_READ_WAIT` seconds, or until `DROPBOX_FIX_READ_MAX` seconds have passed since it started

##### Example: a growing file is read past DROPBOX_FIX_READ_WAIT

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2` and `slow.pdf` whose read returns after about five seconds and makes it local, and whose allocated blocks grow by one at every `%b` read once its read has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `slow.pdf` is read once, stderr has a `done in` line and no `stopped after` line, stdout contains `downloaded=1` and `still_online_only=0`, and the exit code is 0

##### Example: a growing file is stopped at DROPBOX_FIX_READ_MAX

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, the run takes four to ten seconds of wall time, stdout contains `still_online_only=1`, no read process is left running, and the exit code is 2

##### Example: the blocks are read once after each pause

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `stat -f %b` reads the blocks of `grow.pdf` exactly four times between the start of its read and its end, once after each of the four pauses, stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, and the exit code is 2

##### Example: an upper limit below the wait counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=3`, `DROPBOX_FIX_READ_MAX=1`, `grow.pdf` whose read never returns and whose allocated blocks grow by one at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 3s at the upper limit` (not after one), the run takes three seconds or more, and the exit code is 2

##### Example: a read that grows and then stops is stopped after the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=60`, `stall.pdf` whose read never returns and whose allocated blocks grow at its first two `%b` reads after its read starts and then stay the same, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time, and that waits before each sample until the read of that file has started
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has exactly one stop line, which starts with `  stopped after 4s with no growth for 2s` (the wait counts from the last growth, at 2 seconds, not from the start), none that contains `at the upper limit`, the run ends within 20 seconds of wall time, and the exit code is 2

##### Example: a slow stat does not stretch the upper limit

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, `slowstat.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds (a slow `stat`), and that waits before each sample until the read of that file has started, and that counts the samples
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly one `%b` sample of `slowstat.pdf` (one poll, not three), stderr has exactly one stop line, which starts with `  stopped after 4s at the upper limit`, and the exit code is 2

##### Example: a clock exactly at the upper limit has not passed it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=4`, `edge.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds, and that waits before each sample until the read of that file has started (the first check finds the clock at four seconds and one poll, the second at eight and two)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** `read_one` takes exactly two `%b` samples of `edge.pdf`, stderr has exactly one stop line, which starts with `  stopped after 8s at the upper limit`, and the exit code is 2

##### Example: when both limits have passed, the stop line names the one that came first

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=5`, `late.pdf` whose read never returns and whose allocated blocks grow at the first `%b` read after its read starts and then stay the same, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause takes one second and each `%b` sample three (the growth is seen four seconds into the read, so the wait would end at six seconds and the upper limit at five; the next check, at eight seconds, finds both passed)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s at the upper limit (<a> of 3000 bytes allocated on this Mac)`, none that contains `with no growth`, and the exit code is 2

##### Example: when the wait came first, the stop line names no growth

- **GIVEN** the same as the Example above but `DROPBOX_FIX_READ_MAX=7` (the wait would end at six seconds, the upper limit at seven)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s with no growth for 2s (<a> of 3000 bytes allocated on this Mac)`, none that contains `at the upper limit`, and the exit code is 2

##### Example: when both came in the same second, the stop counts as no growth

- **GIVEN** the same as the Example above but `DROPBOX_FIX_READ_MAX=6` (the wait and the upper limit would both end at six seconds)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  stopped after 8s with no growth for 2s (<a> of 3000 bytes allocated on this Mac)`, none that contains `at the upper limit`, and the exit code is 2

##### Example: a read that cannot be stopped at the upper limit names it

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=3`, `DROPBOX_FIX_KILL_WAIT=1`, `stuck.pdf` whose read never returns, whose allocated blocks grow at every `%b` read once its read has started, and which a `BASH_ENV` file reports as still running after TERM and KILL, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample three seconds (the read runs four seconds, not the three of the upper limit; stopping it takes two more)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has the line `  could not be stopped after 4s at the upper limit`, stdout contains `stopped=read_not_stopped`, and the exit code is 2

##### Example: an upper limit of 0 counts as the wait

- **GIVEN** `DROPBOX_FIX_READ_WAIT=2`, `DROPBOX_FIX_READ_MAX=0`, `grow.pdf` whose read never returns and whose allocated blocks grow at every `%b` read once its read has started, and a `BASH_ENV` file whose DEBUG trap sets the shell's clock so that each one-second pause of `read_one` takes one second and its `%b` sample no time
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** stderr has a stop line that starts with `  stopped after 2s at the upper limit` and no usage text, and the exit code is 2

##### Example: a read that ends during the pause is not sampled again

- **GIVEN** `quick.pdf` online-only whose read makes it local, and a `BASH_ENV` file that lets the read end only after `read_one`'s loop has seen it running and before its first one-second pause, and lets `read_one` go on only once the read has ended (for `read_one` this is a read that ends during the pause: its next look at the read is the check after the pause)
- **WHEN** `dropbox-fix.sh download <folder>` runs
- **THEN** no `%b` read of `quick.pdf` happens after its read ended, stdout contains `downloaded=1`, and the exit code is 0
