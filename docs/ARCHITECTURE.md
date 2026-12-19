# Subtle architecture

Subtle should let a speaker look toward the camera, improvise and return to
the script without losing their place. When a device or service fails,
prioritize a stable reading position and a clear way to continue.

## Ownership and isolation

`SubtleCore` owns matching, storage, timing and layout math. Its observable
stores use Combine and its geometry uses CoreGraphics. Keep device access,
windows and SwiftUI in the application so core scenarios run without hardware.

`AppState` coordinates presentation on the main actor. The input tap calculates
RMS and forwards buffers to active recognition requests. Level and speech
callbacks reach the main actor before updating VAD, the transcript, the cursor
or the overlay. The views observe those results through application state.

Voice Sync owns recognition and microphone capture. VAD Pace needs capture
alone. Fixed WPM and Manual remain usable when microphone access fails.
A microphone test must yield ownership when a presentation starts. Do not
interrupt a live talk with a modal recovery prompt. Use a quiet status
indicator and give the speaker an actionable fallback.

## Continuity through handoff

A recognizer restart and a script reset have different meanings. The cursor
belongs to the script. A route change, wake or locale switch must preserve it.
Stopping invalidates outstanding starts, including permission requests that
may finish long after the speaker has paused.

The audio thread can still be appending during rollover. The request box uses
the same lock for appending and swapping requests. Detach retiring requests
before ending audio. During the overlap a retiring session may still supply
a missing word. Merge its tail without replacing newer text or letting an
old error restart the active session.

Use comparable spoken forms on both sides of alignment. Keep original UTF-16
ranges for highlighting, including several spoken words mapped to one written
amount. Prefer holding position over a speculative jump on a common word.
Only deliberate user navigation should move the cursor backward.

## Reading and window behavior

Keep the reading column narrow, centered below the camera and visually joined
to the bezel. Favor a black background and curved lower corners. On external
displays use a top-flush pill. Dim read words without making them illegible,
keep upcoming text crisp and make the current phrase easy to find.

A single TextKit view gives consistent source ranges and line positions.
Smooth short movements and reserve room below the closing lines so the speaker
can finish without looking down. When paused or in Manual mode, wheel nudges
and clicks should feel deliberate and predictable.

The overlay must leave focus with the presentation. AppKit can suppress frame
animations for an inactive panel, so the controller interpolates frames
directly. Keep the top-edge hover target reachable in click-through mode
and the status dot visible when other controls fade. Apply the same sharing
policy to both panels. Verify capture behavior in the intended meeting app.

## Local data and privacy

Recognition requires on-device support. Keep audio in memory and avoid
telemetry or network fallback. User-selected imports need read-only sandbox
access and balanced security-scoped access even when parsing fails.

Flush drafts synchronously before switching away or persisting on shutdown.
Preserve valid preferences when another field is malformed. If the script
store cannot read or back up an existing file, it disables saving to protect
the original. Resolve the file access problem before reloading. Preserve old
script formats during migrations and verify selection survives a round trip.
