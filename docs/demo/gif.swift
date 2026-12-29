// Joins the pictures of frames.mjs into a GIF. Usage: swift gif.swift <folder> <file.gif>
import Foundation
import ImageIO
import UniformTypeIdentifiers

let folder = URL(filePath: CommandLine.arguments[1])
let frames = try String(contentsOf: folder.appending(path: "frames.txt"), encoding: .utf8).split(separator: "\n").map { $0.split(separator: " ") }
guard let gif = CGImageDestinationCreateWithURL(URL(filePath: CommandLine.arguments[2]) as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
    fatalError("The GIF could not be created")
}
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for frame in frames {
    guard let source = CGImageSourceCreateWithURL(folder.appending(path: String(frame[0])) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let hundredths = Double(frame[1]) else { fatalError("\(frame[0]) could not be read") }
    CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: hundredths / 100]] as CFDictionary)
}
guard CGImageDestinationFinalize(gif) else { fatalError("The GIF could not be written") }
