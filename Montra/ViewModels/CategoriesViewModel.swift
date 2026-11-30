import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class CategoriesViewModel {
    private let store: MontraStore
    var categories: [Category] = []
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    func reload() {
        do {
            categories = try store.context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)]))
        } catch { errorMessage = error.localizedDescription }
    }

    func categories(of kind: CategoryKind) -> [Category] { categories.filter { $0.kind == kind } }

    func delete(_ category: Category) {
        store.context.delete(category)   // subcategories + budgets cascade; transactions become uncategorized
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }
}

@MainActor
@Observable
final class CategoryFormViewModel {
    private let store: MontraStore
    let editing: Category?
    var name = ""
    var kind: CategoryKind = .expense
    var iconName = "tag.fill"
    var colorHex = "#0A84FF"
    var subcategoryNames: [String] = []
    var newSubcategory = ""
    var errorMessage: String?

    init(store: MontraStore, editing: Category? = nil, kind: CategoryKind = .expense) {
        self.store = store
        self.editing = editing
        self.kind = kind
        if let c = editing {
            name = c.name; self.kind = c.kind; iconName = c.iconName; colorHex = c.colorHex
            subcategoryNames = c.subcategories.sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
        }
    }

    func addSubcategory() {
        let t = newSubcategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !subcategoryNames.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
        subcategoryNames.append(t)
        newSubcategory = ""
    }

    func save() -> Bool {
        addSubcategory()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        do {
            let all = try store.context.fetch(FetchDescriptor<Category>())
            if all.contains(where: { $0.id != editing?.id && $0.kind == kind && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                errorMessage = ValidationError.duplicateName.localizedDescription
                return false
            }
            let category: Category
            if let c = editing {
                category = c
                category.name = trimmed; category.iconName = iconName; category.colorHex = colorHex
                if category.kind != kind {
                    // Changing type would orphan history; transactions are detached to stay consistent.
                    for t in category.transactions { t.category = nil; t.subcategory = nil }
                    for b in category.budgets { store.context.delete(b) }
                    category.kind = kind
                }
            } else {
                category = Category(name: trimmed, kind: kind, iconName: iconName, colorHex: colorHex, sortOrder: all.count)
                store.context.insert(category)
            }
            // Sync subcategories by name, preserving existing rows (and their transactions).
            let wanted = subcategoryNames
            for sub in category.subcategories where !wanted.contains(where: { $0.caseInsensitiveCompare(sub.name) == .orderedSame }) {
                store.context.delete(sub)
            }
            for (index, subName) in wanted.enumerated() {
                if let existing = category.subcategories.first(where: { $0.name.caseInsensitiveCompare(subName) == .orderedSame }) {
                    existing.sortOrder = index
                } else {
                    let s = Subcategory(name: subName, sortOrder: index)
                    store.context.insert(s)
                    s.category = category
                }
            }
            try store.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
