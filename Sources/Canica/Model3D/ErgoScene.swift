import CanicaCore
import CoreGraphics
import RealityKit

/// The RealityKit entities of the mouse, one per part, in metres.
@MainActor final class ErgoScene {
    let root = Entity()
    private var entities: [ErgoPart: ModelEntity] = [:]
    private var applied: (lit: Set<Control>, appearance: ModelAppearance, accent: CGColor)?

    init(meshes: [ErgoPart: MeshData], materials: ErgoMaterials) throws {
        for (part, data) in meshes where !data.isEmpty {
            let entity = ModelEntity(mesh: try Self.resource(from: data), materials: [materials.material(for: part, lit: false)])
            entity.name = String(describing: part)
            root.addChild(entity)
            entities[part] = entity
        }
    }

    /// Updates the materials that changed since the last call.
    func apply(lit: Set<Control>, materials: ErgoMaterials) {
        let litParts = Set(lit.flatMap(\.litParts))
        let appearanceChanged = applied.map { $0.appearance != materials.appearance || $0.accent != materials.accent } ?? true
        let previous = Set((applied?.lit ?? []).flatMap(\.litParts))
        for (part, entity) in entities {
            let isLit = litParts.contains(part)
            if appearanceChanged || isLit != previous.contains(part) {
                entity.model?.materials = [materials.material(for: part, lit: isLit)]
            }
        }
        applied = (lit, materials.appearance, materials.accent)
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
