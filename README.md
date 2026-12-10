# Mini Excavator

Open `project.godot` in Godot 4 and press **F6** with `main.tscn` open, or **F5** from the project. Hold a key to move the arm and release it to hold the pose. Opposite keys for the same joint cancel. You can operate all three joints together.

| Controls | Action |
| --- | --- |
| Shift + W / S | Drive forward / backward |
| Shift + A / D | Turn the tracks and chassis left / right |
| Shift + Q / E | Rotate the cab and arm left / right on the slew ring |
| R / F | Raise / lower the front dozer blade, including while driving |
| Tab | Switch between third person and the operator's seat |
| Mouse | Orbit in third person or look around in first person |
| Right click | Recenter the active view |
| Escape | Pause and open settings, or resume |

Settings apply immediately and are saved when you resume. Adjust depth of field, look sensitivity, 3D render scale, and vignette. Depth of field defaults to 25%. Set it to 0% to disable it.

The two belts circulate as you drive or turn, leaving dirt tread marks on the ground. The oldest marks are reused during long drives.

### Driving the obstacle course

Start at the near end of the yellow-edged lane beside the pile. Use **Shift + S** to back up a few meters, **Shift + D** to turn toward the lane, and **Shift + W** to drive across. Turn back with **Shift + A** to line up with the course. Raise the blade with **R**, raise the boom with **A**, and curl the bucket with **D** for clearance.

Cross the twin rollers, climb the tabletop, then steer through the alternating banks. Climbing slows the tracks, the chassis rocks when one track climbs higher than the other, and releasing the throttle brings the machine to a stop on the slope. You can run the course in either direction.

### Digging the pile

From the starting position, hold **W + E** for about three quarters of a second to reach out and open the bucket. Hold **Q** until the teeth enter the pile. Use **S + D** to pull the teeth through the soil, then **A + D** to raise and curl the bucket. To dump beside the pile, slew the cab with **Shift + Q** or **Shift + E**, then extend and open with **W + E**.

The teeth cut a groove across their width and slow down under load. Loose soil slumps into steep cuts. The bucket has a finite capacity and spills as it tips. Fallen clumps accumulate wherever they land, so you can dig into the deposited soil again.

Lower the blade with **F** until its edge is just above the ground, then hold **Shift + W** to push a ridge of soil ahead of it. Lowering it farther against the ground can lift the front of the tracks. With the blade raised, the machine can climb onto the pile. Its weight bears on the tracks and the underside of the chassis, and the tracks leave shallow ruts in the loose soil.

### Demolishing the brick wall

The wall to the right of the soil pile is 3 m wide, 1.5 m high and one brick thick. From the starting pose, hold **Shift + Q** for about a second to point the bucket at the wall. Hold **W + E** to reach into the wall, then **Q** to rake through the bricks. The loaded arm joints slow while you press into bonded bricks and regain full speed as the bricks break away. Bricks above a gap fall when they lose their support.

To lead with the blade, slew the cab aside with **Shift + E** for about two seconds. Turn the tracks toward the wall with **Shift + A** for about a second, then drive through with **Shift + W**. The blade, tracks, undercarriage, and cab all push bricks and can break the wall on impact.

To pick up the debris, bring the open bucket down beside the loose bricks. Hold **S + D** to scoop, then **A** to lift. Slew the cab with **Shift + Q** or **Shift + E** with the bucket curled to carry the load. Use **W + E** to tip the bricks out. Loose bricks come to rest and move again on contact with the boom, stick, or bucket. Restart the scene to rebuild the wall.

| Joint | Negative rotation | Positive rotation | Godot travel from asset rest | Initial play angle |
| --- | --- | --- | --- | --- |
| Boom | A raises | Q lowers | −32° to +20° | −9° |
| Stick | W extends | S tucks | −84° to 0° | −34° |
| Bucket | E uncurls | D curls | −125° to 0° | −53° |
| Blade | R raises | F lowers | −26° to +9° | −7° |

The hinges rotate about local **+X**. The model uses meters and faces **−Y** in Blender and **+Z** in Godot. At the source pose it is approximately 1.69 m wide, 4.12 m long, and 2.12 m high. Each pivot's position is the center of the corresponding pin, measured from the mesh.

| Pivot | Blender pin center (X, Y, Z) in meters | Blender rotation limits |
| --- | --- | --- |
| Boom | (−0.13419, −0.78567, 0.82373) | −32° to +20° |
| Stick | (−0.13419, −2.79864, 1.83340) | −84° to 0° |
| Bucket | (−0.13419, −2.00205, 0.98071) | −130° to −5° |
| Blade | (0.0055, −0.3267, 0.2539) | −26° to +9° |

The saved Blender pose is 0° at the boom and stick and −5° at the bucket. Godot treats that pose as 0° for each joint. The boom, stick, and bucket cylinders pivot at their attachment pins. The bucket linkage uses fixed-length rocker and coupler links, and the hoses flex between their attachment frames.

Lower the boom with **Q** until the bucket touches the ground. Extend the stick with **W** or open the bucket with **E** to bring it down sooner. Once the bucket makes contact, further downward movement levers the chassis away from the bucket, lifting the near end of the tracks. Raise the boom with **A** to settle the tracks back down. If you slew the cab before lowering the arm, the chassis tips away from the new contact direction.

`excavator.tscn` wraps the imported model and owns the controller. Set the initial joint angles and movement speeds in the wrapper's Inspector. In the rigged Blender file, **Undercarriage** holds the tracks and blade, and **Base** pivots on the center of the slew ring. The cab, arm, and hoses follow **Base**. The Blender file keeps the source mesh and its materials in the hidden **Original Mesh** collection. The rig uses glTF-compatible versions of the procedural materials and retains the original logo.
