HSRMeshScale: the machine's MeshScale mesh — enrollment, up/down, peer table, setup keys and control-plane federation. Load `HSRMeshScale.status`, then `import HSRMeshScale`.

Every function takes an optional `on:` machine id and runs `meshscale` there: `try HSRMeshScale.peers(on: "k3x9pa")` reads the box's peer table while the script runs on the Mac.

Start with `HSRMeshScale.status`: it answers enrollment, up/down, the machine's mesh address and DNS zone, then its peers. Not enrolled? Enroll with `HSRMeshScale.enroll(HSRMeshScale.Enroll().setupKey(key))` (mint a key with `HSRMeshScale.setupKey(label:)`) or `.tcsToken(token)` in place of `.setupKey`. A device belongs to one control plane; `.force(true)` on the request switches it. `HSRMeshScale.up` and `.down` toggle the mesh without touching enrollment.

`HSRMeshScale.setupKey`, `.federate` and `.federations` ask the control plane as the machine's Alight Account, which needs `meshscale:Administer`; there is no token to pass. `HSRMeshScale.setupKey` mints enrollment keys, `HSRMeshScale.federate(endpoint:_:)` links two meshes into one merged map, its request (`HSRMeshScale.Federate().tcsToken(token)`) carrying the proof (TCS decides with `meshscale:Federate`; `.secret(shared)` for meshes outside TCS), `HSRMeshScale.federations()` lists links. To reach a control plane that is not the default, set `.management(url)` on the federation request or pass `management:` to the other two.

Each call returns an `HSRCommandResult` whose `output` is the command's answer. Long answers (status, peers, federations) come 40 lines a page; the last line names the call for the next page (`HSRMeshScale.peers(page: 2)`). Credentials never appear in process arguments: the plugin hands them to `meshscale` through its environment.
