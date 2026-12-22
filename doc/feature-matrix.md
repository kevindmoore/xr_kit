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
| Anchor persistence | `createAnchor(persist: true)`, `restoreAnchor`, `unpersistAnchor`, `persistedAnchorIds` | `Anchor.persist`, `Anchor.load`, `Anchor.unpersist`, `getPersistedAnchorUuids`; `AnchorPersistenceMode.LOCAL` turned on first | `SCENE_UNDERSTANDING_COARSE` | unit, widget, `tool/aura_anchor_persistence.sh` | experimental; verified on Aura across an app restart (not yet a puck reboot); deleted on uninstall |
| Main panel pose | `mainPanelPose(anchorId:)`, `setMainPanelPose(pose, anchorId:)` | `mainPanelEntity.transformPoseTo`, `setPose` in its parent's space | none (`SCENE_UNDERSTANDING_COARSE` for anchors) | unit | experimental; awaiting Aura check |
| Flutter panels on anchors | `openExperimentalPanel(parent: XrPanelParent.anchor, anchorId:)` | `PanelEntity` parented to the anchor's `AnchorSpace` | `SCENE_UNDERSTANDING_COARSE` | unit, widget | experimental; awaiting Aura check |
| Other spaces (activity, scene poses) | — | SceneCore `ScenePose`, `Space` | none | — | unavailable |
| Hand tracking | `hand(side)`, `XrHand`, `XrHandJoint` | ARCore `Hand.left/right`, `HandTrackingMode.BOTH` | `HAND_TRACKING` | Kotlin unit (joint order), unit, widget, integration, hands-on | experimental; verified on Aura |
| Pinch | `XrHand.pinchDistance`, `isPinching()` | — (Dart, thumb and index tips) | `HAND_TRACKING` | unit, widget, hands-on | experimental; verified on Aura |
| Spatial sound at the main panel | `loadSound`, `playSound(sound)`, `stopSound`, `unloadSound` | SceneCore `SpatialSoundPool`, `PointSourceParams` on `MainPanelEntity`; plain `SoundPool` without `SPATIAL_AUDIO` | none | unit, widget, integration | experimental; verified on Aura (integration, hands-on) |
| Spatial sound at an anchor | `playSound(sound, anchorId:)` | `SpatialSoundPool` on the anchor's `AnchorSpace` | `SCENE_UNDERSTANDING_COARSE` (for the anchor) | unit, widget, integration, hands-on | experimental; verified on Aura |
| Streamed audio, sound fields | — | `SpatialMediaPlayer`, `SoundFieldAttributes`, `SpatialAudioTrack` | none | — | unavailable |
| 3D models | `loadModel`, `placeModel`, `moveModel`, `removeModel`, `unloadModel` | SceneCore `GltfModel`, `GltfModelEntity` under `ActivitySpace` or an anchor's `AnchorSpace`; needs `SPATIAL_3D_CONTENT` | none (`SCENE_UNDERSTANDING_COARSE` for anchors) | unit, widget, integration, hands-on | experimental; verified on Aura |
| Panel depth testing | `setPanelDepthTest` | `Scene.panelClippingConfig` | none | unit, widget | experimental; awaiting Aura check |
| glTF animation | — | `GltfAnimation` (`ExperimentalGltfAnimationApi`) | none | — | unavailable |
| Surfaces (planes) | `planes()` | ARCore `Plane.subscribe`, `PlaneTrackingMode.HORIZONTAL_AND_VERTICAL` | `SCENE_UNDERSTANDING_COARSE` | unit, widget, integration, hands-on | experimental; verified on Aura |
| Environment geometry | `setEnvironment(model)` | `SpatialEnvironment.preferredSpatialEnvironment` with a `GltfModel`; needs `APP_ENVIRONMENT` | none | unit, widget, hands-on | experimental; on Aura the origin is near head height and only the floor has shown |
| Passthrough opacity | `setPassthroughOpacity`, `passthroughOpacity` | `SpatialEnvironment.preferredPassthroughOpacity`; needs `PASSTHROUGH_CONTROL` | none | unit, widget, hands-on | experimental; verified on Aura |
| Hit testing (real surfaces) | `hitTest(origin, direction)`, `XrHit` | ARCore `hitTest(session, Ray)` (planes) | `SCENE_UNDERSTANDING_COARSE` | unit, widget | experimental; awaiting Aura check. Hitting virtual content (`ScenePose.hitTest`) is not covered |
| Display type | `displayBlendMode()`, `XrDisplayBlendMode` | `XrDevice.getPreferredDisplayBlendMode()` | none | unit, widget | awaiting Aura check (expected additive) |
| Extra panel parent | `openExperimentalPanel(parent: XrPanelParent.activitySpace)`, `XrExperimentalPanel.parent` | `PanelEntity` parented to `scene.activitySpace` instead of `mainPanelEntity`; edge placement converted with `transformPoseTo` | none | unit, widget | experimental; awaiting Aura check |
| Extra panel position memory | `openExperimentalPanel(restoreLastPose:)`, `experimentalPanelPose`, `forgetExperimentalPanelPose` | last `PanelEntity.getPose()` kept per id on close, in memory | none | unit, widget | experimental; awaiting Aura check |
| Grabbing, moving and tapping models | `setModelInteraction`, `modelEvents`, `XrModelEvent` | `MovableComponent.createSystemMovable` + `EntityMoveListener`, `InteractableComponent` (press and release under 5 degrees is a tap) | none | unit, widget | experimental; awaiting Aura check |
| Pinning panels to surfaces | `openExperimentalPanel(pinToSurfaces: true)` | `MovableComponent.createAnchorable` (any plane); plane detection turned on first | `SCENE_UNDERSTANDING_COARSE` | unit, widget | experimental; awaiting Aura check |
| QR codes | `qrCodes()`, `XrQrCode` | ARCore `QrCode.subscribe`, `QrCodeTrackingMode.DYNAMIC` (falls back to `STATIC`) | `SCENE_UNDERSTANDING_COARSE` | unit, widget | experimental; awaiting Aura check |
| Skybox, image-based lighting | — | `ImageBasedLightingAsset.createFromZip` | none | — | unavailable |

## Notes

- The Aura's display is see-through, yet it reports `APP_ENVIRONMENT`
  and `PASSTHROUGH_CONTROL`: passthrough requests visibly dim the
  glasses, and an environment model shows only its floor so far.
- "Extra panel" rows depend on a second Flutter engine; each costs about
  an engine's memory (about 135 MB PSS in a debug build on the Aura).

## Not yet covered (review of Jetpack XR 1.0, 2026-12-20)

Public SceneCore, ARCore and runtime 1.0 features with no xr_kit API yet.
Aura support is unknown unless noted; check the capability or session
configuration on the device before building any of them.

| Feature | xr_kit (Dart) | Jetpack XR | Permission | Tests | Status |
| --- | --- | --- | --- | --- | --- |
| Image and object tracking | — | ARCore `AugmentedImage`, `AugmentedObject` | `SCENE_UNDERSTANDING_COARSE` | — | unavailable |
| Depth maps | — | ARCore `Depth`, `DepthEstimationMode` | `SCENE_UNDERSTANDING_FINE` | — | unavailable |
| Video and stereo surfaces | — | `SurfaceEntity` | none | — | unavailable |
| Embedding another Activity in a panel | — | `ActivityPanelEntity` (`EMBED_ACTIVITY`, reported by the Aura) | none | — | unavailable |
| Procedural meshes and materials | — | `MeshEntity`, `CustomMesh`, `KhronosPbrMaterial`, `KhronosUnlitMaterial`, `Texture` | none | — | unavailable |
| Sound effects and spatial media | — | `SoundEffectPool`, `SpatialMediaPlayer`, `SpatialAudioTrack`, `PositionalAudioComponent` | none | — | unavailable (short clips covered by `playSound`) |
| Face and eye tracking | — | ARCore `Face`, `Eye`, `FaceTrackingMode`, `EyeTrackingMode` | `FACE_TRACKING`, `EYE_TRACKING_*` | — | unavailable; likely not on the Aura |
| Geospatial (VPS) | — | ARCore `Geospatial`, `GeospatialMode` | location, ARCore API key | — | unavailable |
| Recommended content box, window size | — | `ActivitySpace.recommendedContentBoxInFullSpace`, `SpatialWindow` | none | — | unavailable |
| Gestures (tilt, experimental) | — | ARCore `Interaction`, `TiltGesture` (`ExperimentalGesturesApi`) | none | — | unavailable; experimental upstream |
