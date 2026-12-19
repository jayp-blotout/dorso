import Foundation

/// Every user-visible Live view string, in one place so tests can check each key resolves.
enum LiveViewCopy {
    static func name(_ row: LiveMetric) -> String {
        L("live.metric.\(row.rawValue)")
    }

    static func name(_ metric: PoseMetric) -> String {
        L("live.metric.\(metric.rawValue)")
    }

    static func status(_ status: LiveStatus) -> String {
        switch status {
        case .noPerson: return L("live.status.noPerson")
        case .good: return L("live.status.good")
        case .drifting: return L("live.status.drifting")
        case .bad(let issue): return issue.map { L("live.issue.\($0.rawValue)") } ?? L("live.status.slouching")
        }
    }

    static func sample(_ sample: TuningSample) -> String {
        let label = L(sample.kind == .shouldWarn ? "live.sample.bad" : "live.sample.fine")
        guard let metric = sample.metric else { return label }
        return label + " · " + name(metric)
    }

    /// The honest one-liner for the last tuning action; nil when there is nothing to say.
    static func result(_ result: TuningResult) -> String {
        switch result {
        case .saved(let metric, let old, let new, let clamped):
            let limit = LiveMetricFormatter.format(new, metric: metric, signed: false)
            guard clamped else { return L("live.result.saved", name(metric), limit) }
            let key = new <= old ? "live.result.savedStrictest" : "live.result.savedLoosest"
            return L(key, name(metric), limit)
        case .alreadyPast(let metric):
            return L("live.result.alreadyPast", name(metric))
        case .alreadyWithin:
            return L("live.result.alreadyWithin")
        case .refused(.indistinguishable):
            return L("live.result.same")
        case .refused(.lookingDown):
            return L("live.result.lookingDown")
        case .refused(.noSkeleton):
            return L("live.noSkeleton")
        case .conflict:
            return L("live.result.conflict")
        case .recalibrateSuggested(.manyConflicts):
            return L("live.recalibrate.conflicts")
        case .recalibrateSuggested:
            return L("live.recalibrate")
        case .sampleRemoved:
            return L("live.result.removed")
        case .reset:
            return L("live.reset.done")
        }
    }

    /// After a saved "This is fine": hysteresis can hold a current warning until they sit up past the limit.
    static func savedHint(_ result: TuningResult?, kind: TuningKind?) -> String? {
        guard kind == .isFine, case .saved = result else { return nil }
        return L("live.result.savedFineHint")
    }

    /// Fine-tune's recalibrate block: only when the calibration truly has no skeleton.
    static func needsSkeleton(_ availability: LiveViewAvailability, snapshot: TuningSnapshot) -> Bool {
        availability == .live(hasSkeleton: false) || !snapshot.hasSkeleton
    }

    static func suggestsRecalibration(_ result: TuningResult?) -> Bool {
        if case .recalibrateSuggested = result { return true }
        return false
    }

    static func empty(_ availability: LiveViewAvailability) -> String? {
        switch availability {
        case .airPods: return L("live.empty.airPods")
        case .permissionDenied: return L("live.empty.permission")
        case .noCamera: return L("live.empty.noCamera")
        case .disabled: return L("live.empty.disabled")
        case .notCalibrated: return L("live.empty.notCalibrated")
        case .calibrating: return L("live.empty.calibrating")
        case .paused(.away): return L("live.empty.away")
        case .paused(.timed), .paused(.other): return L("live.empty.paused")
        case .startingCamera: return L("live.empty.starting")
        case .live: return nil
        }
    }

    /// The empty state's button title, if it has an action.
    static func emptyAction(_ availability: LiveViewAvailability) -> String? {
        switch availability {
        case .airPods: return L("live.useCamera")
        case .permissionDenied: return L("live.openPrivacy")
        case .disabled: return L("live.enable")
        case .notCalibrated: return L("live.calibrate")
        case .paused(.timed): return L("live.resume")
        default: return nil
        }
    }
}
