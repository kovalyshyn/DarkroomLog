import Foundation
import SwiftData
import SwiftUI

extension FilmDevStep {
    /// An unattached duplicate: same name, time and agitation scheme.
    func copy() -> FilmDevStep {
        let c = FilmDevStep(name: name, seconds: seconds, order: order)
        c.agitationEnabled = agitationEnabled
        c.agitationInitialSeconds = agitationInitialSeconds
        c.agitationIntervalSeconds = agitationIntervalSeconds
        c.agitationDurationSeconds = agitationDurationSeconds
        return c
    }
}

extension FilmRoll {
    var sortedDevSteps: [FilmDevStep] {
        devSteps.sorted { $0.order < $1.order }
    }

    private func renumberDevSteps(_ ordered: [FilmDevStep]) {
        for (i, s) in ordered.enumerated() { s.order = i }
    }

    func appendDevStep(_ step: FilmDevStep, context: ModelContext) {
        var ordered = sortedDevSteps
        ordered.append(step)
        context.insert(step)
        devSteps.append(step)
        renumberDevSteps(ordered)
    }

    func insertDevStep(_ step: FilmDevStep, after existing: FilmDevStep, context: ModelContext) {
        var ordered = sortedDevSteps
        let index = ordered.firstIndex { $0.persistentModelID == existing.persistentModelID }
            .map { $0 + 1 } ?? ordered.count
        ordered.insert(step, at: index)
        context.insert(step)
        devSteps.append(step)
        renumberDevSteps(ordered)
    }

    func removeDevStep(_ step: FilmDevStep, context: ModelContext) {
        devSteps.removeAll { $0.persistentModelID == step.persistentModelID }
        context.delete(step)
        renumberDevSteps(sortedDevSteps)
    }

    func moveDevSteps(fromOffsets: IndexSet, toOffset: Int) {
        var ordered = sortedDevSteps
        ordered.move(fromOffsets: fromOffsets, toOffset: toOffset)
        renumberDevSteps(ordered)
    }

    /// Copies `other`'s steps into this roll. With `replace`, existing steps are deleted first.
    func copyDevSteps(from other: FilmRoll, replace: Bool, context: ModelContext) {
        guard other.persistentModelID != persistentModelID else { return }
        let source = other.sortedDevSteps
        if replace {
            for s in devSteps { context.delete(s) }
            devSteps.removeAll()
        }
        for s in source {
            appendDevStep(s.copy(), context: context)
        }
    }
}
