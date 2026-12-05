Load `HSRFileToolbox.formats` and import `HSRFileToolbox` in the person's own Work conversation. Select relative paths inside its Work folder. Choose new output names in existing directories. Never send local contents to an online converter or execute decoded data.

Discover conversions with `let choices = try HSRFileToolbox.formats("mp4")`. Supply only the lowercase extension, including compound names such as `tar.gz`. This lookup reads no files. Choose a returned extension for the new path. For example, when MP3 is offered, use `try HSRFileToolbox.convert(input: "movie.mp4", output: "sound.mp3")`. Repeat for each requested input. Do not retry an unsupported pair by running a command.

Start with `try HSRFileToolbox.inspect(input: "diagram.png")`. For an image, choose PNG, JPEG, WebP, TIFF, BMP, GIF, AVIF or JPEG XL with a matching extension. For example, `try HSRFileToolbox.image(input: "diagram.png", output: "diagram.jxl", format: .jxl)`. For one ordered document, use `try HSRFileToolbox.pdf(inputs: ["cover.png", "photo.jpg"], output: "report.pdf")` with 1 to 16 images.

For bytes, call `try HSRFileToolbox.encode(input: "notes.txt", output: "notes.b64", encoding: .base64)` or reverse the process with `decode` and a fresh destination. Other choices are `.base64url`, `.hex`, `.percent` and `.gzip`. Return the relative output path and size.
