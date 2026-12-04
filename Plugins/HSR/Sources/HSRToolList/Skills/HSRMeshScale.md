HSRMeshScale: the machine's MeshScale mesh — enrollment, up/down, peer table, setup keys and control-plane federation. Load `HSRMeshScale.status`, then `import HSRMeshScale`.

Every function takes an optional `on:` machine id and runs `meshscale` there: `try HSRMeshScale.peers(on: "k3x9pa")` reads the box's peer table while the script runs on the Mac.

Start with `HSRMeshScale.status`: it answers enrollment, up/down, the machine's mesh address and DNS zone, then its peers. Not enrolled? Enroll with `HSRMeshScale.enroll(setupKey:)` (mint one with `HSRMeshScale.setupKey(label:)`) or `HSRMeshScale.enroll(tcsToken:)`. A device belongs to one control plane; `enroll(force: true)` switches it. `HSRMeshScale.up` and `.down` toggle the mesh without touching enrollment.

`HSRMeshScale.setupKey`, `.federate` and `.federations` ask the control plane as the machine's Alight Account, which needs `meshscale:Administer`; there is no token to pass. `HSRMeshScale.setupKey` mints enrollment keys, `HSRMeshScale.federate(endpoint:tcsToken:)` links two meshes into one merged map (TCS decides with `meshscale:Federate`; use `secret:` for meshes outside TCS), `HSRMeshScale.federations()` lists links. Pass `management:` to reach a control plane that is not the default.

Each call returns an `HSRCommandResult` whose `output` is the command's answer. Long answers (status, peers, federations) come 40 lines a page; the last line names the call for the next page (`HSRMeshScale.peers(page: 2)`). Credentials never appear in process arguments: the plugin hands them to `meshscale` through its environment.
