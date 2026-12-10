# Aircraft and PDX asset notes

The existing Boeing 737-800 remains the default deformable aircraft: its fuselage,
wing, engines, tail, landing gear, and aerodynamic surfaces are the original
node-and-beam simulation in `Game.swift`. Do not replace that solver with a rigid
render-only model.

`AirportScenery.swift` contains Swift-authored SceneKit airport geometry and a
variant catalog. The geometry is original code, not third-party scenery data.

## Third-party aircraft model source / attribution

The upstream [amvlab/aircraft-models](https://github.com/amvlab/aircraft-models)
repository publishes `models/B737_nologo.glb` under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Attribution: **amvlab, “3D Aircraft Models,” CC BY 4.0**. The upstream repository
also publishes A320-family assets, but does not list an A321 model. A320 is not
being represented as an A321. No upstream binary model is vendored in this change;
verify the exact aircraft variant and provide attribution before importing any
third-party model into the app.
