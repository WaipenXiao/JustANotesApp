import Foundation
import SwiftUI

struct FolderItem: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var colorHex: String
    var parentID: UUID?
    var sortOrder: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#0A84FF",
        parentID: UUID? = nil,
        sortOrder: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.parentID = parentID
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    var color: Color {
        Color(hex: colorHex)
    }

    static let presetColors: [(name: String, hex: String)] = [
        ("Azul", "#0A84FF"),
        ("Índigo", "#5E5CE6"),
        ("Morado", "#BF5AF2"),
        ("Rosa", "#FF375F"),
        ("Rojo", "#FF453A"),
        ("Naranja", "#FF9F0A"),
        ("Amarillo", "#FFD60A"),
        ("Verde", "#30D158"),
        ("Menta", "#63E6E2"),
        ("Gris", "#8E8E93")
    ]
}
