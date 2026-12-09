# macOS Continuity Camera Fix

A fix for macOS Continuity Camera discovered through reverse engineering with ChatGPT.

## Table of Contents

1. [The problem](#1-the-problem)
2. [The fix / Usage](#2-the-fix--usage)
3. [The full story](#3-the-full-story)
4. [File descriptions — as explained by ChatGPT](#4-file-descriptions--as-explained-by-chatgpt)

---

## 1. The problem

My MacBook Pro would never detect my iPhone as a webcam, even though other Continuity features, including Handoff, iPhone Mirroring, Universal Clipboard and automatic AirPods switching, worked. The same iPhone also worked as a camera with my Apple TV.

Neither the camera nor the microphone of my iPhone appeared in macOS, whether I connected it wirelessly or via USB. There was also no Continuity Camera toggle in **System Settings → General → AirDrop & Continuity**.

The following message appeared in the `ContinuityCaptureAgent` system logs:

```text
skipping because Continuity Camera is disabled on the host side
```

**Tested ~~only~~ on my setup:**

- MacBook Pro 14-inch (M1 Pro)
- macOS 27.2.1 (build 26B131)
- iPhone 15 Pro (iOS 27.2.1)


Update: It has already helped [another Reddit users](https://www.reddit.com/r/macbook/comments/1y4hyna/continuity_camera_disabled_on_the_host_side_on/)!

## 2. The fix / Usage

> **Disclaimer:** I'm not particularly experienced with macOS internals, reverse engineering or Objective-C. Both utilities were written by ChatGPT during our investigation, and I cannot personally vouch for their safety or compatibility with other systems. They rely on undocumented Apple APIs. Review the source code before running it and use it at your own risk. This fix has been verified on my setup and independently confirmed by [another Reddit users](https://www.reddit.com/r/macbook/comments/1y4hyna/continuity_camera_disabled_on_the_host_side_on/).

You will need Apple's Xcode Command Line Tools. If they are not already installed, run:

```sh
xcode-select --install
```

Open Terminal and run the following commands to clone this repository and enter its directory:

```sh
git clone https://github.com/quantumaks/macos-continuity-camera-fix.git
cd macos-continuity-camera-fix
```

### Step 1 — Check the preference

Compile and run the diagnostic utility:

```sh
clang -framework Foundation cc-read.m -o cc-read
./cc-read
```

On my Mac, the relevant output was:

```text
Domain: com.mitchellh.ghostty
Key: global/continuitycapture/enabled-on-mac
Value: 0
Type: __NSCFBoolean
```

`Value: 0` means the API returned `false`. The reported domain may differ depending on your terminal application or calling process.

If the value is already `1`, is `(null)`, or the utility fails, this particular fix is not confirmed to address your problem. Do not proceed blindly.

### Step 2 — Enable Continuity Camera

If the diagnostic utility returns the Boolean value `0`, compile and run the second utility:

```sh
clang -framework Foundation cc-enable.m -o cc-enable
./cc-enable
```

The expected output, if the write succeeds, is:

```text
Before: 0
After: 1
```

You can run `./cc-read` again to check the value from a separate process.

### Step 3 — Restart the agent and test the camera

Close any applications currently using the camera, then run:

```sh
pkill -x ContinuityCaptureAgent
```

macOS should restart the agent when needed. Make sure Continuity Camera is enabled on your iPhone, Personal Hotspot is off, and your devices are otherwise configured for Continuity Camera. Lock your iPhone, place it near your Mac in landscape orientation, and open Photo Booth or FaceTime.

In my case, as soon as I opened Photo Booth after applying the fix, Apple's native **iPhone as a Webcam** onboarding window appeared. Continuity Camera started working, and the fix persisted after rebooting my Mac.

Interestingly, the Continuity Camera toggle in System Settings is still missing.

Neither utility requires `sudo`, disabling System Integrity Protection (SIP), or modifying system binaries.

## 3. The full story

It all started with a magnetic iPhone mount for my MacBook. I realized that I had never actually been able to use my iPhone as a webcam on my Mac, despite having a compatible setup and regularly using other features of the Apple ecosystem.

Together with ChatGPT, I decided to investigate. What started as ordinary troubleshooting eventually turned into a reverse-engineering session involving Apple's private frameworks, ARM64 assembly and the Objective-C Runtime.

### From basic troubleshooting to system logs

We started with the usual checks: Continuity settings, USB connectivity, camera and microphone availability, and restarting the devices. Finder recognized my iPhone, but neither Photo Booth nor the system's audio input settings listed it.

We then inspected the logs of `ContinuityCaptureAgent`:

```sh
log show --last 15m --info \
  --predicate 'process == "ContinuityCaptureAgent"'
```

Initially, we found repeated messages such as `No valid device to onboard`. After restarting the agent, however, a much more interesting message appeared:

```text
-[CMContinuityCaptureDiscoverySession activate]_block_invoke,
skipping because Continuity Camera is disabled on the host side
```

This suggested that the Mac was skipping camera discovery because of a local setting or condition, rather than simply failing to connect to the iPhone.

We found a [Reddit post describing the same error](https://www.reddit.com/r/macbook/comments/1y4hyna/continuity_camera_disabled_on_the_host_side_on/), but we did not have a confirmed solution from that discussion.

We checked ordinary preferences using `defaults`, inspected system Feature Flags, checked for device management restrictions, examined `rapportd` logs and even booted macOS in Safe Mode. None of these steps resolved the problem or revealed the setting we were looking for.

### Reverse engineering

At this point, we decided to investigate the code responsible for that log message directly.

Using Apple's own `otool` and `dyld_info` utilities, we inspected the dependencies, imported symbols, strings and disassembled ARM64 code of `CMContinuityCaptureHost.framework`.

Among its imports, we found the following symbol from `CMCapture.framework`:

```text
_FigCaptureProprietaryDefaultsContinuityCaptureEnabledOnMacKey
```

Inspecting the strings in `CMCapture.framework` then revealed a likely preference key:

```text
global/continuitycapture/enabled-on-mac
```

ChatGPT also analyzed the disassembly of `CMContinuityCaptureDiscoverySession`. We identified a Boolean-like field at offset `0xA0`, which the discovery activation code checks before proceeding. The constructor and change observer appeared to default to `true` when no preference object was returned.

We also identified methods responsible for observing changes to this setting. Everything pointed towards a preference controlling whether Continuity Camera discovery was enabled on the Mac.

### Finding the API behind the preference

Further inspection led us to the private Objective-C class `AVCaptureProprietaryDefaultsSingleton`, implemented in `AVFCapture.framework` and accessible through Apple's capture frameworks.

We investigated a protected AV preferences plist, but the exact key was not present there. Rather than manually editing system files, ChatGPT wrote a small Objective-C inspection program that dynamically loaded the private framework and listed the class's methods using the Objective-C Runtime.

That program revealed both a getter and a setter:

```objc
+ (id)objectForKey:(id)key;
+ (void)setObject:(id)object forKey:(id)key;
```

ChatGPT then wrote a diagnostic utility, `cc-read.m`, to read the actual value of the preference through this API.

The result was exactly what we had been looking for:

```text
Key: global/continuitycapture/enabled-on-mac
Value: 0
Type: __NSCFBoolean
```

The API was returning `false`.

### Finally, a working camera

ChatGPT generated a second utility, `cc-enable.m`, which uses the same private API to set that preference to `true`.

I ran it, opened Photo Booth, and immediately saw Apple's native Continuity Camera onboarding window. I honestly couldn't believe it.

I rebooted my Mac afterwards to verify that the change was persistent. The camera still worked.

The funniest part is that the onboarding window itself says the feature can be configured in AirDrop & Continuity settings on the Mac — the exact place where the toggle is still missing on my machine.

We never established why the preference was initially set to `false`, why the toggle is missing, or where the preference is physically stored. However, we found a working way to restore the feature on my Mac without patching Apple's binaries, disabling SIP or reinstalling macOS.

All that reverse engineering just to change a single Boolean from `false` to `true`.

**It Just Works™ — eventually.**

## 4. File descriptions — as explained by ChatGPT

The following technical descriptions were provided by ChatGPT, which also generated both utilities during the investigation.

Both utilities dynamically load Apple's private `AVFCapture.framework` using `dlopen()` and locate the `AVCaptureProprietaryDefaultsSingleton` Objective-C class using `NSClassFromString()`.

They invoke existing Apple methods through `objc_msgSend()` with function-pointer signatures matching the method types discovered during runtime inspection. Neither utility patches or replaces system code.

### `cc-read.m`

A diagnostic utility that:

- Loads the private AVFCapture framework.
- Locates the proprietary preferences class.
- Retrieves the preferences domain associated with the calling process using `proprietaryDefaultsDomainForClient`.
- Reads `global/continuitycapture/enabled-on-mac` using `objectForKey:`.
- Prints the domain, key, returned value and Objective-C class of that value.

The utility does not intentionally write or change any preferences. A returned Boolean `0` indicates that the API reports the setting as disabled; `1` indicates that it reports it as enabled. A `null` result is inconclusive.

The reported client domain is not necessarily the physical storage location of the preference. The exact storage mechanism was not established during the investigation.

### `cc-enable.m`

A utility that attempts to restore Continuity Camera discovery on the Mac by:

- Loading the same private framework and locating the same Objective-C class.
- Checking that the required getter and setter methods are available.
- Reading and printing the current value of the preference.
- Passing the Objective-C Boolean object `@YES` to Apple's private `setObject:forKey:` method for the key `global/continuitycapture/enabled-on-mac`.
- Reading the value again and printing the result.

Unlike `cc-read.m`, this utility intentionally modifies a system preference. It targets one specific key and does not directly edit plist files, modify system binaries or disable security mechanisms.

The setter has a `void` return type, so a successful process exit alone does not prove that the preference was changed. Verify the value using `cc-read` and confirm that Continuity Camera actually works.

These are experimental utilities using undocumented APIs. Apple may change their implementation, permissions, behavior or availability in future macOS releases. The observed result on one machine does not guarantee the same result on another.
