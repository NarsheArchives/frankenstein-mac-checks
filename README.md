# Frankenstein Mac dialogue checks

The developer testing mode has a separate app and data folder. Native tests create synthetic Intel or Apple Silicon components, then Universal components with the same pack. They check explicit registration, setup, play, output verification, changed builds, malformed packs, backups and revocation. The test profile exists only on the runner. The workflow never publishes tester registrations, a development ZIP or any game files.

The workflow runs the previous 2.1 regression suite, then builds the dual-architecture preview from source with generated build profiles. The new test uses the 3.0 dialogue scripts and a temporary, synthetic app. The workflow keeps its ZIP on the runner and publishes no download.

On a Mac the second suite compiles the three AppleScript dialogs and launches the packaged Bash entry point with a CPU-matched stub and library. It checks identification, setup, three play modes, failure handling and cleanup. It does not click through Finder, run real Atlas or establish Catalina compatibility.

This repository checks the published Mac dialogue preview in **headless Godot 4.4.1**. It contains four published scripts and a small test project. All dialogue panels, input events and pack data for the tests are generated on the runner.

## Running the checks

Open [Mac dialogue preview](https://github.com/NarsheArchives/frankenstein-mac-checks/actions/workflows/apple-silicon.yml) in Actions and choose **Run workflow** on **main**. Select the standard Apple Silicon or Intel runner for macOS 26 or macOS 15, then open the run summary when the job finishes. A repository maintainer must start each run. The job only runs on a public repository. It verifies the official Godot download with SHA-512 before launching it.

To run locally on Apple Silicon with the official Godot 4.4.1 editor installed in Applications, run this from the repository root.

```sh
python3 -B -u tests/run.py /Applications/Godot.app/Contents/MacOS/Godot
```

The portable checks also run on Windows and Linux. The launcher checks require macOS. Intel runs exercise only a synthetic app. The public Atlas releases still require Apple Silicon.

## What a pass means

- All four scripts match their published hashes. The unmodified builder refuses the dummy input.
- Godot compiles a tiny stand-in for the base view. A temporary copy of the builder uses the synthetic input and output hashes. The test compares every output byte with an independent Python implementation, checks that an occupied destination is protected and confirms the original input stays unchanged.
- The published preflight can load the remapped view. The probes exercise boxes and history together, boxes alone and history alone. They check speaker names, choices, history limits, opacity, settings recovery and simulated keyboard and controller input.
- The original launcher runs with a temporary app directory that points to stock Godot. The tests check all three modes, check-only startup, paths containing spaces and temporary pack cleanup.

## Scope and privacy

No game installation, disc images, assets, real saves or private builds are needed. Keep them out of this repository and out of workflow logs. The job has read-only repository permissions and publishes only text results. There is no artifact upload.

These tests cannot verify the actual Atlas executable, its native libraries, macOS first-launch prompts, physical controllers, dialogue flicker or gameplay. Those need a local playtest with a separately installed copy of Atlas.

## Previous single-version releases

The [macOS 26.7.3 run](https://github.com/NarsheArchives/frankenstein-mac-checks/actions/runs/52126957327) passed 27 checks per mode and all four launcher paths. The December 27 documentation refresh changed only the instructions and the checksum list. Both copies of `Frankenstein-2.1-Mac-Dialogue-Preview.zip` contain the same four tested scripts.

| 2.1 archive | SHA-256 |
| --- | --- |
| Updated instructions | `109de4de356953d8effba1d83c7f707ca3ff16c544f6c9406fc8665a6586160e` |
| Original instructions | `73f410f80ca11b464192f540a50757cf033398fd4b8bd59693255ca9a04640d1` |

Run `shasum -a 256 Frankenstein-2.1-Mac-Dialogue-Preview.zip` in the download directory to check the archive. For a new preview, review each public script and update its expected hash in `tests/run.py` before rerunning.
