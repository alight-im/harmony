import SwiftUI

/// A starting point on the Images page. Art is a placeholder gradient and
/// symbol until real template images are served.
struct ImageTemplate: Identifiable {
    let id: String
    let title: String
    let prompt: String
    let symbol: String
    let colors: [Color]

    static let trending: [ImageTemplate] = [
        ImageTemplate(
            id: "sketch", title: "Sketch", prompt: "Turn this into a simple hand-drawn sketch",
            symbol: "pencil.and.scribble", colors: [gray(0.86), gray(0.7)]),
        ImageTemplate(
            id: "80s", title: "'80s flashback", prompt: "Restyle this photo as an '80s film snapshot",
            symbol: "sunglasses", colors: [rgb(0.55, 0.42, 0.38), rgb(0.35, 0.3, 0.28)]),
        ImageTemplate(
            id: "stickers", title: "Stickers", prompt: "Make a set of die-cut stickers of this",
            symbol: "face.smiling", colors: [gray(0.9), gray(0.78)]),
        ImageTemplate(
            id: "caricature", title: "Create a caricature",
            prompt: "Create a playful caricature of me surrounded by my hobbies",
            symbol: "theatermasks", colors: [rgb(0.55, 0.68, 0.86), rgb(0.86, 0.6, 0.66)]),
        ImageTemplate(
            id: "dorm", title: "Dorm redesign", prompt: "Redesign this dorm room so it feels cozy",
            symbol: "bed.double", colors: [rgb(0.82, 0.78, 0.7), rgb(0.5, 0.52, 0.42)]),
        ImageTemplate(
            id: "anime", title: "Anime", prompt: "Draw this in a classic anime style",
            symbol: "sparkles", colors: [rgb(0.26, 0.32, 0.62), rgb(0.18, 0.22, 0.45)]),
    ]

    static let templates: [ImageTemplate] = [
        ImageTemplate(
            id: "poster", title: "Poster", prompt: "Design a bold vintage poster about ",
            symbol: "photo.artframe", colors: [rgb(0.86, 0.56, 0.36), rgb(0.72, 0.44, 0.3)]),
        ImageTemplate(
            id: "interior", title: "Interior design", prompt: "Render an isometric room with ",
            symbol: "sofa", colors: [rgb(0.84, 0.7, 0.84), rgb(0.7, 0.56, 0.72)]),
        ImageTemplate(
            id: "logo", title: "Logo", prompt: "Design a clean logo for ",
            symbol: "seal", colors: [rgb(0.8, 0.84, 0.88), rgb(0.62, 0.68, 0.72)]),
        ImageTemplate(
            id: "illustration", title: "Illustration", prompt: "Draw a warm storybook illustration of ",
            symbol: "paintbrush.pointed", colors: [rgb(0.76, 0.72, 0.86), rgb(0.62, 0.58, 0.74)]),
        ImageTemplate(
            id: "headshot", title: "Headshot", prompt: "Turn this photo into a professional headshot",
            symbol: "person.crop.square", colors: [rgb(0.74, 0.7, 0.68), rgb(0.5, 0.46, 0.44)]),
        ImageTemplate(
            id: "icon", title: "Icon", prompt: "Design a set of simple app icons for ",
            symbol: "star.square.on.square", colors: [rgb(0.2, 0.4, 0.4), rgb(0.14, 0.3, 0.3)]),
    ]

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red, green: green, blue: blue)
    }

    private static func gray(_ white: Double) -> Color {
        Color(white: white)
    }
}
