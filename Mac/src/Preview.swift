import Foundation
import CoreGraphics

enum LabelSource:Equatable {
    case pdf(URL,UUID)
    case proof
}

struct PreviewRequest:Equatable {
    let source:LabelSource
    let settings:Settings
    init(_ source:LabelSource,_ values:Settings) {
        self.source=source
        var s=values
        if source == .proof {s.page=1;s.copies=1}
        settings=s
    }

    // Only these controls change the raster. The rest belong to the header.
    func sameImage(as other:Self) -> Bool {
        let a=settings,b=other.settings
        return source==other.source && a.page==b.page && a.paper==b.paper &&
            a.borderless==b.borderless && a.flip==b.flip && a.mirror==b.mirror && a.grayscale==b.grayscale
    }
}

struct PreparedPreview {
    let request:PreviewRequest
    let job:ResultJob
}

// Serialize memory-intensive PDF rendering. A cancelled view task never
// publishes a job, even when Core Graphics finishes after the next edit.
actor PreviewEngine {
    private var cache:(PreviewRequest,Artwork)?
    func prepare(_ request:PreviewRequest,_ resources:URL) async throws -> PreparedPreview {
        try await Task.sleep(nanoseconds:500_000_000)
        try Task.checkCancellation()
        let art:Artwork
        if let (prior,existing)=cache, request.sameImage(as:prior) {
            art=existing
        } else {
            cache=nil
            art=try renderArtwork(request)
            try Task.checkCancellation()
            cache=(request,art)
        }
        let job=try assembleJob(request.settings,resources,art)
        try Task.checkCancellation()
        return PreparedPreview(request:request,job:job)
    }
}
