import CanicaCore
import CoreGraphics
import RealityKit

/// The RealityKit entities of the mouse, one per part, in metres.
@MainActor final class ErgoScene {
    let root = Entity()
    private var entities: [ErgoPart: ModelEntity] = [:]
    private var applied: (states: [ErgoPart: PartState], appearance: ModelAppearance, accent: CGColor)?

    init(meshes: [ErgoPart: MeshData], materials: ErgoMaterials) throws {
        for (part, data) in meshes where !data.isEmpty {
            let entity = ModelEntity(mesh: try Self.resource(from: data), materials: [materials.material(for: part)])
            entity.name = String(describing: part)
            root.addChild(entity)
            entities[part] = entity
        }
    }

    /// Updates only the materials that changed since the last call.
    func apply(lit: Set<Control>, selected: Control?, materials: ErgoMaterials) {
        var states: [ErgoPart: PartState] = [:]
        if let selected { for part in selected.litParts { states[part] = .selected } }
        for control in lit { for part in control.litParts { states[part] = .lit } }
        let appearanceChanged = applied.map { $0.appearance != materials.appearance || $0.accent != materials.accent } ?? true
        for (part, entity) in entities {
            let state = states[part] ?? .rest
            if appearanceChanged || state != (applied?.states[part] ?? .rest) {
                entity.model?.materials = [materials.material(for: part, state: state)]
            }
        }
        applied = (states, materials.appearance, materials.accent)
    }

    private static func resource(from data: MeshData) throws -> MeshResource {
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffer(data.positions.map { $0 * 0.001 })
        descriptor.normals = MeshBuffer(data.normals)
        if !data.uvs.isEmpty { descriptor.textureCoordinates = MeshBuffer(data.uvs) }
        descriptor.primitives = .triangles(data.indices)
        return try MeshResource.generate(from: [descriptor])
    }
}
