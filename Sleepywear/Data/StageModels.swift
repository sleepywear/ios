import CoreML
import Foundation
import Observation
import UniformTypeIdentifiers

/// One epoch's named inputs in, a stage class and per-class probabilities out. Core ML and portable
/// models share it, as in sleepypod (`StageChallenger.swift`), so any of them stages a night the same way.
protocol SleepStageClassifying: Sendable {
    func predict(_ features: [String: Double]) throws -> StagePrediction
}

struct StagePrediction: Sendable, Equatable {
    let classLabel: Int64
    let probabilities: [Int64: Double]
}

enum StageModelError: Error, LocalizedError, Equatable {
    case missingInput(String)
    case missingOutput(String)
    case malformed(String)
    case failedVectors(Int, of: Int)
    case unsupportedContract([String])
    case needsCard
    case unknownFile(String)

    var errorDescription: String? {
        switch self {
        case .missingInput(let name): "The features have no \(name) column"
        case .missingOutput(let name): "The model returned no \(name)"
        case .malformed(let reason): "The model is malformed: \(reason)"
        case .failedVectors(let count, let total): "The model gets \(count) of its own \(total) test vectors wrong, so it isn't the model its card describes"
        case .unsupportedContract(let columns):
            "The model needs \(columns.count) inputs (\(columns.prefix(4).joined(separator: ", "))…) that the ring can't supply. sleepywear builds sleepypod's challenger (4) and pod-native (10) inputs; pod-context models lean on bed-sensor movement."
        case .needsCard: "A Core ML model needs its card (the .card.json with its feature contract and test vectors) chosen with it"
        case .unknownFile(let name): "\(name) isn't a Core ML model or a portable stage model"
        }
    }
}

/// A model's card: the contract it was trained on and the vectors it must reproduce before it's trusted.
/// The same document sleepypod writes beside a Core ML model.
struct StageModelCard: Decodable, Sendable {
    struct TestVector: Decodable, Sendable {
        let inputs: [String: Double]
        let expected: Int64

        private enum CodingKeys: String, CodingKey { case inputs, input, expected, expectedClass, classLabel }

        init(inputs: [String: Double], expected: Int64) {
            self.inputs = inputs
            self.expected = expected
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            inputs = try c.decodeIfPresent([String: Double].self, forKey: .inputs) ?? c.decode([String: Double].self, forKey: .input)
            expected = try c.decodeIfPresent(Int64.self, forKey: .expected)
                ?? c.decodeIfPresent(Int64.self, forKey: .expectedClass)
                ?? c.decode(Int64.self, forKey: .classLabel)
        }
    }
    struct Training: Decodable, Sendable {
        let dataset: String?
        let doi: String?
        let subjects: Int?
    }

    let name: String?
    let version: String
    let testVectors: [TestVector]
    /// Ordered input columns; a card without them is the challenger's four.
    let featureContract: [String]?
    let features: [String]?
    let training: Training?
    let limitations: String?

    var columns: [String] { featureContract ?? features ?? StageFeatures.Contract.challenger.columns }

    private enum CodingKeys: String, CodingKey { case name, version, testVectors, featureContract, features, training, limitations }

    init(name: String?, version: String, testVectors: [TestVector], featureContract: [String]?, training: Training? = nil, limitations: String? = nil) {
        self.name = name
        self.version = version
        self.testVectors = testVectors
        self.featureContract = featureContract
        self.features = nil
        self.training = training
        self.limitations = limitations
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        version = (try? c.decode(String.self, forKey: .version)) ?? (try? c.decode(Double.self, forKey: .version)).map { String($0) } ?? "?"
        testVectors = try c.decode([TestVector].self, forKey: .testVectors)
        featureContract = try? c.decodeIfPresent([String].self, forKey: .featureContract)
        features = try? c.decodeIfPresent([String].self, forKey: .features)
        training = try? c.decodeIfPresent(Training.self, forKey: .training)
        limitations = try? c.decodeIfPresent(String.self, forKey: .limitations)
    }

    func failingVectors(_ classifier: any SleepStageClassifying) -> Int {
        testVectors.filter { (try? classifier.predict($0.inputs).classLabel) != $0.expected }.count
    }
}

/// A compiled Core ML classifier run through the generic API, so any model with the right inputs loads.
final class CoreMLStageClassifier: SleepStageClassifying, @unchecked Sendable {
    private let model: MLModel
    let columns: [String]

    init(contentsOf url: URL, columns: [String]) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        model = try MLModel(contentsOf: url, configuration: configuration)
        self.columns = columns
    }

    func predict(_ features: [String: Double]) throws -> StagePrediction {
        var dictionary: [String: MLFeatureValue] = [:]
        for column in columns {
            guard let value = features[column] else { throw StageModelError.missingInput(column) }
            dictionary[column] = MLFeatureValue(double: value)
        }
        let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: dictionary))
        // coremltools names the outputs classLabel/classProbability; Create ML names them after the target.
        let outputs = model.modelDescription.outputDescriptionsByName
        let labelName = outputs.keys.first { $0 == "classLabel" } ?? outputs.first { $0.value.type == .int64 }?.key ?? "classLabel"
        let probabilityName = outputs.keys.first { $0 == "classProbability" } ?? outputs.first { $0.value.type == .dictionary }?.key ?? "classProbability"
        guard let label = output.featureValue(for: labelName), label.type == .int64 else { throw StageModelError.missingOutput(labelName) }
        var probabilities: [Int64: Double] = [:]
        for (key, value) in output.featureValue(for: probabilityName)?.dictionaryValue ?? [:] {
            if let key = key as? Int64 ?? (key as? NSNumber)?.int64Value { probabilities[key] = value.doubleValue }
        }
        let total = probabilities.values.reduce(0, +)
        if total > 0 { probabilities = probabilities.mapValues { $0 / total } }
        return StagePrediction(classLabel: label.int64Value, probabilities: probabilities)
    }
}

/// sleepypod's portable stage model: a random forest as plain trees, or a logistic regression as weights,
/// as `personal-stage-model.ts` validates it. Evaluated directly, no Core ML needed.
struct PortableStageModel: Codable, Sendable, SleepStageClassifying {
    struct Tree: Codable, Sendable {
        /// Split feature per node, -1 at a leaf; then thresholds, children and four class votes per node.
        let f: [Int]
        let t: [Double]
        let l: [Int]
        let r: [Int]
        let v: [[Double]]
    }
    struct Logistic: Codable, Sendable {
        let mean: [Double]
        let scale: [Double]
        let coef: [[Double]]
        let intercept: [Double]
        let classIndices: [Int]
    }
    struct TestVector: Codable, Sendable {
        let inputs: [String: Double]
        let expected: Int64
    }

    let version: String
    let kind: String
    let featureContract: [String]
    let trees: [Tree]?
    let logistic: Logistic?
    let trainedAt: String?
    let source: String?
    let testVectors: [TestVector]

    /// Structural checks sleepypod also makes, then its own test vectors.
    func validate() throws {
        guard StageFeatures.Contract.matching(featureContract) != nil else { throw StageModelError.unsupportedContract(featureContract) }
        let n = featureContract.count
        switch kind {
        case "forest":
            guard let trees, !trees.isEmpty else { throw StageModelError.malformed("a forest needs trees") }
            for tree in trees {
                let count = tree.f.count
                guard count > 0, tree.t.count == count, tree.l.count == count, tree.r.count == count, tree.v.count == count else {
                    throw StageModelError.malformed("tree arrays differ in length")
                }
                for i in 0..<count {
                    if tree.f[i] >= 0 {
                        guard tree.f[i] < n, tree.l[i] > i, tree.l[i] < count, tree.r[i] > i, tree.r[i] < count else {
                            throw StageModelError.malformed("node \(i) is inconsistent")
                        }
                    }
                    guard tree.v[i].count == 4 else { throw StageModelError.malformed("leaf votes must have four classes") }
                }
            }
        case "logistic":
            guard let lr = logistic else { throw StageModelError.malformed("a logistic model needs weights") }
            let rows = lr.classIndices.count == 2 ? 1 : lr.classIndices.count
            guard lr.mean.count == n, lr.scale.count == n, lr.coef.count == rows, lr.coef.allSatisfy({ $0.count == n }),
                  lr.intercept.count == rows, lr.classIndices.allSatisfy({ (0..<4).contains($0) }) else {
                throw StageModelError.malformed("logistic weights don't match the contract and classes")
            }
        default:
            throw StageModelError.malformed("unknown kind \(kind)")
        }
        guard !testVectors.isEmpty else { throw StageModelError.malformed("no test vectors") }
        let failing = testVectors.filter { (try? predict($0.inputs).classLabel) != $0.expected }.count
        if failing > 0 { throw StageModelError.failedVectors(failing, of: testVectors.count) }
    }

    func predict(_ values: [String: Double]) throws -> StagePrediction {
        let x = try featureContract.map { column -> Double in
            guard let v = values[column], v.isFinite else { throw StageModelError.missingInput(column) }
            return v
        }
        var probabilities = [Double](repeating: 0, count: 4)
        if kind == "forest" {
            let trees = self.trees ?? []
            for tree in trees {
                var node = 0
                while tree.f[node] >= 0 { node = x[tree.f[node]] <= tree.t[node] ? tree.l[node] : tree.r[node] }
                let votes = tree.v[node]
                let total = votes.reduce(0, +)
                for c in 0..<4 { probabilities[c] += total > 0 ? votes[c] / total : 0.25 }
            }
            let count = Double(max(trees.count, 1))
            probabilities = probabilities.map { $0 / count }
        } else if let lr = logistic {
            var zed = [Double](repeating: 0, count: x.count)
            for i in x.indices where lr.scale[i] != 0 { zed[i] = (x[i] - lr.mean[i]) / lr.scale[i] }
            let scores = lr.coef.indices.map { k in zed.indices.reduce(lr.intercept[k]) { $0 + lr.coef[k][$1] * zed[$1] } }
            if lr.classIndices.count == 2 {
                let p = 1 / (1 + exp(-scores[0]))
                probabilities[lr.classIndices[1]] = p
                probabilities[lr.classIndices[0]] = 1 - p
            } else {
                let top = scores.max() ?? 0
                let exps = scores.map { exp($0 - top) }
                let total = exps.reduce(0, +)
                for (k, c) in lr.classIndices.enumerated() { probabilities[c] = exps[k] / total }
            }
        } else {
            throw StageModelError.missingOutput("weights")
        }
        var best = 0
        for c in 1..<4 where probabilities[c] > probabilities[best] { best = c }
        return StagePrediction(classLabel: Int64(best),
                               probabilities: Dictionary(uniqueKeysWithValues: probabilities.enumerated().map { (Int64($0.offset), $0.element) }))
    }
}

/// The ways a night can be staged when the ring didn't: the built-in rules, the bundled challenger, and any
/// model imported from Files. Each model is checked against its own test vectors before it's offered.
@MainActor @Observable
final class StageModelLibrary {
    struct Model: Identifiable {
        let id: String
        let name: String
        let version: String
        let kind: String
        let isBundled: Bool
        let trainedOn: String?
        let limitations: String?
        let contract: StageFeatures.Contract
        let classifier: any SleepStageClassifying

        /// SF Symbols has no Core ML glyph; `brain` stands in for it, braces for a portable JSON model.
        var symbol: String { kind == "Core ML" ? "brain" : "curlybraces" }

        /// The model's stage for each 5-minute epoch of the night it could score.
        func stages(_ inputs: NightStagingInputs, night: Summary.Night) -> [(offset: TimeInterval, stage: SleepStage)] {
            Staging.modelStages(inputs, night: night, classifier: classifier, contract: contract)
        }
    }

    static let rulesID = "rules"

    private(set) var models: [Model] = []
    /// A model on disk that no longer loads, so the reason is shown rather than the model silently vanishing.
    private(set) var problems: [String] = []
    /// `rulesID` or a model's id; UserDefaults "staging.method".
    var selectedID: String {
        didSet { UserDefaults.standard.set(selectedID, forKey: "staging.method") }
    }

    var selected: Model? { models.first { $0.id == selectedID } }

    init() {
        selectedID = UserDefaults.standard.string(forKey: "staging.method") ?? "challenger"
        reload()
    }

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "StageModels", directoryHint: .isDirectory)
    }

    static let modelTypes: [UTType] = [.json, UTType(filenameExtension: "mlmodel") ?? .data]

    func reload() {
        var loaded: [Model] = []
        var problems: [String] = []
        if let modelURL = Bundle.main.url(forResource: "SleepStageChallenger", withExtension: "mlmodelc"),
           let cardURL = Bundle.main.url(forResource: "SleepStageChallenger.card", withExtension: "json") {
            do {
                loaded.append(try Self.coreML(id: "challenger", name: "Challenger", modelURL: modelURL, cardURL: cardURL, bundled: true))
            } catch {
                problems.append("Challenger: \(error.localizedDescription)")
            }
        }
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                loaded.append(try Self.load(folder: folder))
            } catch {
                problems.append("\(folder.lastPathComponent): \(error.localizedDescription)")
            }
        }
        models = loaded
        self.problems = problems
        if selectedID != Self.rulesID, selected == nil { selectedID = loaded.first?.id ?? Self.rulesID }
    }

    private static func coreML(id: String, name: String? = nil, modelURL: URL, cardURL: URL, bundled: Bool) throws -> Model {
        let card = try JSONDecoder().decode(StageModelCard.self, from: Data(contentsOf: cardURL))
        guard let contract = StageFeatures.Contract.matching(card.columns) else { throw StageModelError.unsupportedContract(card.columns) }
        let classifier = try CoreMLStageClassifier(contentsOf: modelURL, columns: card.columns)
        let failing = card.failingVectors(classifier)
        if failing > 0 { throw StageModelError.failedVectors(failing, of: card.testVectors.count) }
        return Model(id: id, name: name ?? card.name ?? id, version: card.version,
                     kind: "Core ML", isBundled: bundled,
                     trainedOn: card.training.map { [$0.dataset, $0.subjects.map { "\($0) people" }].compactMap { $0 }.joined(separator: ", ") },
                     limitations: card.limitations, contract: contract, classifier: classifier)
    }

    private static func load(folder: URL) throws -> Model {
        let id = folder.lastPathComponent
        let portable = folder.appending(path: "model.json")
        if FileManager.default.fileExists(atPath: portable.path) {
            let model = try JSONDecoder().decode(PortableStageModel.self, from: Data(contentsOf: portable))
            try model.validate()
            return Model(id: id, name: id, version: model.version, kind: model.kind == "logistic" ? "Logistic" : "Forest",
                         isBundled: false, trainedOn: model.source, limitations: nil,
                         contract: StageFeatures.Contract.matching(model.featureContract) ?? .challenger, classifier: model)
        }
        return try coreML(id: id, modelURL: folder.appending(path: "model.mlmodelc"), cardURL: folder.appending(path: "card.json"), bundled: false)
    }

    /// Copies chosen files into the library: a portable `.json` model on its own, or a `.mlmodel` with its card.
    /// Nothing is kept unless it loads and passes its test vectors.
    func importModels(_ urls: [URL]) async throws {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        let coreML = urls.filter { $0.pathExtension.lowercased() == "mlmodel" }
        let json = urls.filter { $0.pathExtension.lowercased() == "json" }
        for url in urls where !["mlmodel", "json"].contains(url.pathExtension.lowercased()) {
            throw StageModelError.unknownFile(url.lastPathComponent)
        }
        var cards: [URL] = []
        for url in json {
            if let model = try? JSONDecoder().decode(PortableStageModel.self, from: Data(contentsOf: url)) {
                try model.validate()
                let folder = try Self.newFolder(named: url.deletingPathExtension().lastPathComponent)
                try FileManager.default.copyItem(at: url, to: folder.appending(path: "model.json"))
            } else {
                cards.append(url)
            }
        }
        for model in coreML {
            let stem = model.deletingPathExtension().lastPathComponent
            guard let card = cards.first(where: { $0.lastPathComponent.hasPrefix(stem) }) ?? (coreML.count == 1 ? cards.first : nil) else {
                throw StageModelError.needsCard
            }
            let compiled = try await MLModel.compileModel(at: model)
            let folder = try Self.newFolder(named: stem)
            do {
                try FileManager.default.moveItem(at: compiled, to: folder.appending(path: "model.mlmodelc"))
                try FileManager.default.copyItem(at: card, to: folder.appending(path: "card.json"))
                _ = try Self.load(folder: folder)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
        reload()
    }

    func remove(_ model: Model) {
        guard !model.isBundled else { return }
        try? FileManager.default.removeItem(at: Self.directory.appending(path: model.id, directoryHint: .isDirectory))
        reload()
    }

    private static func newFolder(named name: String) throws -> URL {
        let base = name.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "-", options: .regularExpression)
        var folder = directory.appending(path: base, directoryHint: .isDirectory)
        var suffix = 2
        // "challenger" is the bundled model's id.
        while FileManager.default.fileExists(atPath: folder.path) || folder.lastPathComponent == "challenger" {
            folder = directory.appending(path: "\(base)-\(suffix)", directoryHint: .isDirectory)
            suffix += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
