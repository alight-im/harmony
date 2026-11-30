HSRAWS: AWS services and operations as typed Swift, through the computer's AWS CLI. Search with `HSR.searchTools("lightsail")`, then load a single function with `HSR.loadTools(["Lightsail.instances"])`. In a later script import its service module, `import HSRAWSLightsail`.

Functions take required arguments and one request whose options are set in any order. For example:

```swift
import HSRAWSLightsail
let result = try Lightsail.instances(Lightsail.GetInstancesRequest().region("us-east-1").maxItems(20))
print(result)
```

The request's `region` and `profile` default to the computer's configuration. Outputs retain the AWS members in their generated Swift names; identifiers and enumerations are open string types, and timestamps are ISO 8601 strings. Calls throw AWS errors with their codes.

The CLI fetches and merges pages; set the request's `maxItems` to stop early. Streamed bodies use Work-folder files; inspect each loaded function's header for its required arguments.

Destructive operations (delete, terminate, remove, revoke, deregister, disable, purge, …) take `confirmed: Bool` with no default and are refused without `true`: ask the person first. Credentials come from the computer (AWS_* environment, ~/.aws profiles, SSO); an expired SSO session fails with a credentials error: ask the person to sign in again.

`HSRAWS.call(service: "ec2", operation: "describe-regions", input: "{}")` runs any CLI operation with JSON input. The ungrouped module also provides `HSRAWS.copy`, `HSRAWS.presign`, `HSRAWS.removeObjects` and `HSRAWS.costSummary`; their request values carry options such as `HSRAWS.Transfer().recursive(true)`.
