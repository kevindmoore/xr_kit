# Android XR issue: overlapping panels are drawn in the wrong order

Draft for Google's Android XR issue tracker. It is not filed yet; whoever
files it should check it, attach the dumps, and remove this line.

## Summary

In Full Space, when spatial panels overlap, the compositor doesn't draw them
far to near. A panel nearer to the user can be painted over by the main panel
or by another panel that is farther away. The order changes as the head moves,
even when nothing else moves. Panel depth testing
(`PanelClippingConfig(isDepthTestEnabled = true)`, the default) is on, and
turning it off or on again makes no difference.

## Environment

- Device: XREAL Aura glasses on the Android XR puck (`axrpuck`, model
  `Android_XR_Puck`)
- Jetpack XR 1.0.0: `androidx.xr.scenecore`, `androidx.xr.arcore`,
  `androidx.xr.runtime`
- Full Space; display blend mode additive

## Minimal repro

An Activity in Full Space, with plain `View`s (no Flutter needed):

```kotlin
val session = (Session.create(activity) as SessionCreateSuccess).session
session.scene.requestFullSpace()
// Turn on device tracking first, and wait for ArDevice to report TRACKING:
// Anchor.create fails with XR_ERROR_TIME_INVALID before the session has a
// frame.
session.configure(Config.Builder(session.config)
    .setDeviceTracking(DeviceTrackingMode.LAST_KNOWN).build())

// An anchor at the main panel, so +z points from the main panel to the user.
val scene = session.scene
val mainPose = scene.mainPanelEntity.transformPoseTo(Pose(), scene.perceptionSpace)
val anchor = (Anchor.create(session, mainPose) as AnchorCreateSuccess).anchor
val space = AnchorSpace.create(session, anchor)

fun slab(color: Int) = View(activity).apply { setBackgroundColor(color) }

// FAR: 0.25 m in front of the main panel. NEAR: 0.6 m in front.
// Both overlap the main panel and each other.
PanelEntity.create(session, slab(Color.YELLOW), IntSize2d(720, 900), "far",
    Pose(Vector3(0.15f, 0.05f, 0.25f)), space)
PanelEntity.create(session, slab(Color.CYAN), IntSize2d(720, 900), "near",
    Pose(Vector3(-0.1f, -0.05f, 0.6f)), space)
```

Then move the head back and forth about 20 cm. Adding a third panel as a
child of the main panel (beside it) makes the problem easier to see.

**Expected:** NEAR always covers FAR, and both always cover the main panel.

**Actual:** from some head positions, the main panel and the side panel are
drawn over FAR, and FAR is drawn over NEAR, although they are farther away.
At other positions the order is right.

## Evidence

The system UI scene graph (`adb shell dumpsys activity service
com.android.systemui`) shows each panel's `globalRenderOrder` (first drawn =
lowest). The world positions and the `camera` node give each panel's distance
from the head. Samples from 2026-12-21 (SURFACE panels, depth testing on,
`isDepthTestEnabled=true` in the activity's `ComputedActivityConfig`):

| Time | Drawn first to last (distance from head) | Correct far-to-near order |
| --- | --- | --- |
| 21:53:10 | far 0.77 m, main 0.95 m, side 1.14 m, near 0.72 m | side, main, far, near |
| 21:54:55 | far 0.68 m, main 0.96 m, side 1.08 m, near 0.69 m | side, main, near, far |

FAR is drawn first although it is the second-nearest panel, so the farther
main and side panels are painted over it. This is what the user sees.

- With `TextureView`-backed panels instead of `SurfaceView` (the views put in
  the panels), 11 of 21 samples were wrong; the order flipped as the user
  moved.
- Setting `scene.panelClippingConfig = PanelClippingConfig(isDepthTestEnabled
  = false)` and then `true` while the panels were open didn't change the
  order or what was seen.
- In a larger app (same device), 50 dumps were taken while the user moved. Three of its panels kept
  the same relative order whatever their distance; only the main panel and
  one side panel swapped. No distance measure tried (centre distance, view
  depth, distance to the panel's plane, nearest point of its bounds) matches
  the observed order.

SceneCore 1.0 has no public API to set a panel's draw order, so apps can't
work around this.

## Repro app

`example/` in xr_kit (Flutter): Diagnostics → Full Space → "Panel draw
order" opens the FAR and NEAR panels on an anchor at the main panel.
`tool/panel_draw_order.sh` prints the draw order, the head position and the
depth-test state once a second.
