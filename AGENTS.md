# Mini-excavator project plan

## Goal

Rig `mini-excavator.blend` and create a new Godot 4 project that opens to a playable 3D scene with the excavator on flat ground. Keep the excavator base stationary and let the player operate the boom, stick, and bucket independently from the keyboard.

| Key | Input action | Motion |
| --- | --- | --- |
| Q | `boom_raise` | Raise the boom |
| A | `boom_lower` | Lower the boom |
| W | `stick_extend` | Swing the stick outward about its hinge |
| S | `stick_tuck` | Swing the stick inward about its hinge |
| E | `bucket_uncurl` | Open the bucket |
| D | `bucket_curl` | Curl the bucket inward |

## 1. Inspect and rig the Blender model

- Open `mini-excavator.blend` and inspect the base, boom, stick, bucket, hinge locations, and any visible cylinders or linkage. Confirm the model scale and forward direction. Save a rigged working copy as `mini-excavator-rigged.blend`.
- Build a rigid parent-child hierarchy from `Base` to `Boom` to `Stick` to `Bucket`. Use a named pivot object at each hinge and attach the corresponding rigid mesh parts to it. Align each pivot's local rotation axis with its hinge pin and establish a repeatable rest pose.
- Pose each joint through its usable range. Record its local axis, direction signs, rest angle, and minimum and maximum angles. Check for visible clipping in common combined poses. If visible cylinders or linkage need to move to stay attached, identify their attachment points and reproduce their motion in Godot.
- Export a `.glb` with the hierarchy, pivot transforms, meshes, and materials. Confirm the three pivots survive Godot import and rotate about the expected hinge axes before wiring up the controller.

## 2. Build the Godot prototype

- Open `project.godot` at the repository root and keep the exported `.glb` in `assets/`. Create a main scene with a flat ground plane, an excavator instance resting on it, a light, and a fixed three-quarter camera that shows all three joints throughout normal operation.
- Add the six actions in Godot's Input Map. Attach the controller to a wrapper scene so the controller survives asset reimports. Resolve the imported `Boom`, `Stick`, and `Bucket` pivots from the wrapper.
- On each physics tick, read the paired actions for each joint. Advance the joint angle at a configurable speed using elapsed time, clamp it to the measured limits, and apply it about the hinge's local axis relative to its rest pose. Releasing both keys holds the current angle. Holding both directions for a joint cancels its motion. Different joints can move at the same time.

## 3. Verify in play mode

- Run the main scene from a fresh project import. Confirm the excavator sits on the ground, its materials load, and the camera shows the entire arm.
- Test each key from a neutral pose, then hold it until the corresponding limit. Confirm the motion matches the table, stops cleanly, and reverses immediately on the paired key.
- Confirm the boom carries the stick and bucket, the stick carries the bucket, and the bucket key moves only the bucket and its linkage. Check that the base remains stationary, releasing a key holds the pose, opposite keys cancel, and multiple joints can move together.
- Deliver `mini-excavator-rigged.blend`, the `.glb` in `assets/`, and the playable Godot project at the repository root with its main scene configured.

Use the Blender and Godot MCP tools where they help with inspection, editing, or verification. If a needed MCP is unavailable or fails, tell the user which step it affects and continue with the local editor or command line where available.
