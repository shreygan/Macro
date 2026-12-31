// Removes GPS location data from eval photos without re-encoding them.
// Usage: swift Tools/Evals/strip-gps.swift <photo>...
// Example: swift Tools/Evals/strip-gps.swift Macro/Debug/Evals.bundle/meals/*/*.jpeg

import Foundation
import ImageIO

var failed = false
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let type = CGImageSourceGetType(source)
    else {
        print("skipped (not an image): \(path)")
        continue
    }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    guard properties?[kCGImagePropertyGPSDictionary] != nil else {
        print("no GPS: \(path)")
        continue
    }

    let temporary = url.deletingLastPathComponent().appendingPathComponent(".strip-" + url.lastPathComponent)
    guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, type, 1, nil) else {
        print("failed: \(path)")
        failed = true
        continue
    }
    // kCGImageMetadataShouldExcludeGPS alone leaves GPS in HEIC files, so the GPS tags are also
    // removed from a copy of the metadata, which replaces the original instead of merging with it.
    var options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
    if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
        let stripped = CGImageMetadataCreateMutableCopy(metadata)
    {
        let tags = (CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag]) ?? []
        for tag in tags {
            guard let prefix = CGImageMetadataTagCopyPrefix(tag) as String?,
                let name = CGImageMetadataTagCopyName(tag) as String?,
                prefix == "exif" && name.hasPrefix("GPS") || prefix == "GPS"
            else { continue }
            CGImageMetadataRemoveTagWithPath(stripped, nil, "\(prefix):\(name)" as CFString)
        }
        options[kCGImageDestinationMetadata] = stripped
        options[kCGImageDestinationMergeMetadata] = false
    }
    var error: Unmanaged<CFError>?
    guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &error) else {
        print("failed: \(path) \(error.map { String(describing: $0.takeRetainedValue()) } ?? "")")
        try? FileManager.default.removeItem(at: temporary)
        failed = true
        continue
    }
    guard let check = CGImageSourceCreateWithURL(temporary as CFURL, nil),
        (CGImageSourceCopyPropertiesAtIndex(check, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] == nil
    else {
        print("failed (GPS still present): \(path)")
        try? FileManager.default.removeItem(at: temporary)
        failed = true
        continue
    }
    do {
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        print("stripped: \(path)")
    } catch {
        print("failed: \(path) \(error.localizedDescription)")
        failed = true
    }
}
exit(failed ? 1 : 0)
