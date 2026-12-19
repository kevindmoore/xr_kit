# Feature matrix

Each Jetpack XR feature against its xr_kit equivalent (plan section 5).
Status uses four words only:

- **verified on Aura**: run on the XREAL Aura and recorded in
  `decision-record.md`.
- **experimental**: implemented, API may change; verification noted.
- **untested**: implemented or planned, not yet run on hardware.
- **unavailable**: not offered by xr_kit (yet), or not offered by the
  platform.

All rows need Android XR (spatial API feature) and Jetpack XR 1.0.0, so
min SDK is 34 throughout. None needs a runtime permission unless stated.
On phones and other platforms every row falls back to
`isXrDevice == false` / `XrSpaceMode.unavailable`, and requests throw
`XrErrorCode.unsupported`.

| Feature | xr_kit (Dart) | Jetpack XR (native) | Permission | Test | Status |
|---|---|---|---|---|---|
| Capability snapshot | `XrKit.capabilities()`, `XrCapabilities` | `PackageManager` features, `scene.spatialCapabilities` | none | unit, widget, integration | verified on Aura |
| Change events | `XrKit.capabilityChanges` | `addSpatialCapabilitiesChangedListener` | none | unit, integration (20 alternating events) | verified on Aura |
| Home ↔ Full Space | `requestFullSpace()`, `requestHomeSpace()` | `scene.requestFullSpace/HomeSpace` | none | integration, 10 round trips | verified on Aura |
| Main panel move/resize in Full Space | automatic | `MovableComponent.createSystemMovable`, `ResizableComponent` | none | hands-on | verified on Aura |
| State kept across space changes | automatic (needs `configChanges`) | Activity not recreated | none | hands-on, lifecycle script | verified on Aura |
| Session lifecycle | automatic | `Session.create(context, lifecycleOwner)` | none | `tool/aura_lifecycle.sh` | verified on Aura |
| Extra panel (own engine) | `openExperimentalPanel` / `closeExperimentalPanel` | `PanelEntity` + `FlutterEngineGroup` | none | unit, widget, integration | experimental; verified on Aura (surface and texture) |
| Extra panel placement and size | `placement`, `widthPx`, `heightPx` | `PanelEntity.setPose`, `IntSize2d` | none | Kotlin unit (offsets), unit, integration | experimental; verified on Aura |
| Orbiter-style toolbar | `openExperimentalPanel(placement: below, …)` | small `PanelEntity` parented to main panel | none | widget, integration | experimental; verified on Aura |
| Orbiters (Compose for XR) | — | `Orbiter` exists only in Compose for XR, not SceneCore | — | — | unavailable |
| More than one extra panel | `openExperimentalPanel(id: …)`, `closeExperimentalPanel(id: …)` | one `PanelEntity` and engine per id, capped at 4 | none | unit, widget, integration | experimental; verified on Aura (4 at once, cap enforced) |
| Camera stills (world-facing) | — (use the `camera` package) | CameraX via `camera` | `CAMERA` | `camera_probe/` widget tests; hands-on | verified on Aura with `camera` package; not in xr_kit (see decision record 12) |
| Head pose | `headPose()`, `XrTrackedPose` | ARCore `ArDevice`, `DeviceTrackingMode.LAST_KNOWN` | `HEAD_TRACKING` | Dart unit (pose math), Kotlin unit (conversion), widget, integration | experimental; verified on Aura |
| Pose math | `XrPose.compose`, `inverse`, `XrQuaternion.rotate`, `yawDegrees` | — (Dart) | none | unit | experimental |
| Anchors | `createAnchor`, `anchor`, `detachAnchor` | ARCore `Anchor.create`, `Anchor.detach` | `SCENE_UNDERSTANDING_COARSE` | unit, widget, integration | experimental; verified on Aura (1 mm drift still) |
| Anchor markers | `createAnchor(…, label:)` | native panel on SceneCore `AnchorSpace`; turns off scene panel depth testing (flicker) | `SCENE_UNDERSTANDING_COARSE` | widget, hands-on | experimental; verified on Aura |
| Runtime permissions | `requestPermission`, `hasPermission` | `Activity.requestPermissions` | per permission | unit, widget, hands-on | experimental; verified on Aura |
| Anchor persistence, Flutter panels on anchors | — | `Anchor.persist`, `AnchorSpace` | `SCENE_UNDERSTANDING_COARSE` | — | unavailable |
| Other spaces (activity, scene poses) | — | SceneCore `ScenePose`, `Space` | none | — | unavailable |
| Hand tracking | `hand(side)`, `XrHand`, `XrHandJoint` | ARCore `Hand.left/right`, `HandTrackingMode.BOTH` | `HAND_TRACKING` | Kotlin unit (joint order), unit, widget, integration, hands-on | experimental; verified on Aura |
| Pinch | `XrHand.pinchDistance`, `isPinching()` | — (Dart, thumb and index tips) | `HAND_TRACKING` | unit, widget, hands-on | experimental; verified on Aura |
| Spatial sound at the main panel | `loadSound`, `playSound(sound)`, `stopSound`, `unloadSound` | SceneCore `SpatialSoundPool`, `PointSourceParams` on `MainPanelEntity`; plain `SoundPool` without `SPATIAL_AUDIO` | none | unit, widget, integration | experimental; verified on Aura (integration, hands-on) |
| Spatial sound at an anchor | `playSound(sound, anchorId:)` | `SpatialSoundPool` on the anchor's `AnchorSpace` | `SCENE_UNDERSTANDING_COARSE` (for the anchor) | unit, widget, integration, hands-on | experimental; verified on Aura |
| Streamed audio, sound fields | — | `SpatialMediaPlayer`, `SoundFieldAttributes`, `SpatialAudioTrack` | none | — | unavailable |
| 3D models | `loadModel`, `placeModel`, `moveModel`, `removeModel`, `unloadModel` | SceneCore `GltfModel`, `GltfModelEntity` under `ActivitySpace` or an anchor's `AnchorSpace`; needs `SPATIAL_3D_CONTENT` | none (`SCENE_UNDERSTANDING_COARSE` for anchors) | unit, widget, integration, hands-on | experimental; verified on Aura |
| Panel depth testing | `setPanelDepthTest` | `Scene.panelClippingConfig` | none | unit, widget | experimental; awaiting Aura check |
| glTF animation, model input | — | `GltfAnimation` (`ExperimentalGltfAnimationApi`), `InteractableComponent` | none | — | unavailable |
| Surfaces (planes) | `planes()` | ARCore `Plane.subscribe`, `PlaneTrackingMode.HORIZONTAL_AND_VERTICAL` | `SCENE_UNDERSTANDING_COARSE` | unit, widget, integration, hands-on | experimental; verified on Aura |
| Environment geometry | `setEnvironment(model)` | `SpatialEnvironment.preferredSpatialEnvironment` with a `GltfModel`; needs `APP_ENVIRONMENT` | none | unit, widget, hands-on | experimental; on Aura the origin is near head height and only the floor has shown |
| Passthrough opacity | `setPassthroughOpacity`, `passthroughOpacity` | `SpatialEnvironment.preferredPassthroughOpacity`; needs `PASSTHROUGH_CONTROL` | none | unit, widget, hands-on | experimental; verified on Aura |
| Skybox, image-based lighting | — | `ImageBasedLightingAsset.createFromZip` | none | — | unavailable |

## Notes

- The Aura's display is see-through, so environment and passthrough
  controls have nothing to change there. Rows that depend on them need a
  headset to verify.
- "Extra panel" rows depend on a second Flutter engine; each costs about
  an engine's memory (about 135 MB PSS in a debug build on the Aura).
