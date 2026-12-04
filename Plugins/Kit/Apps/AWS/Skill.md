HSRAWS: AWS services and operations as typed Swift, through the computer's AWS CLI. Every operation is a typed function: find it with `HSR.searchTools("ec2 instances")` and load just the ones you need, several at once, by their own names: `HSR.loadTools(["EC2.instances", "Lambda.functions"])`. That answers each one's header and the exact fields of its result. Loading a whole service (`HSRAWS.EC2`) answers hundreds of headers you will not use. In a later script import each service's module, `import HSRAWSEC2`.

Functions take required arguments and one request whose options are set in any order. For example:

```swift
import HSRAWSLightsail
let result = try Lightsail.instances(Lightsail.GetInstancesRequest().region("us-east-1").maxItems(20))
Show(result.instances ?? []).title("Instances").column("Name", \.name).badge("State", \.state?.name)
```

Read the typed fields; never turn a result into JSON or parse JSON in a script. `Show` results, only what the next step needs, with `.inChat()` for what answers the person. In a loop over regions, gather the rows and show them once at the end; catch each region's error and go on: one region that does not answer must not end the rest.

The request's `region` and `profile` default to the computer's configuration. Outputs retain the AWS members in their generated Swift names; identifiers and enumerations are open string types, and timestamps are ISO 8601 strings. Calls throw AWS errors with their codes.

The CLI fetches and merges pages; set the request's `maxItems` to stop early. Streamed bodies use Work-folder files; inspect each loaded function's header for its required arguments.

Destructive operations (delete, terminate, remove, revoke, deregister, disable, purge, …) take `confirmed: Bool` with no default and are refused without `true`: ask the person first. Credentials come from the computer (AWS_* environment, ~/.aws profiles, SSO); an expired SSO session fails with a credentials error: ask the person to sign in again.

`HSRAWS.call` is only for an operation `HSR.searchTools` does not find: it takes and answers untyped text, so nothing checks a field's name. Do not use it to avoid loading a function. The ungrouped module also provides `HSRAWS.copy`, `HSRAWS.presign`, `HSRAWS.removeObjects` and `HSRAWS.costSummary`; their request values carry options such as `HSRAWS.Transfer().recursive(true)`.
