import SwiftUI

struct CategoriesView: View {
    let env: AppEnvironment
    @State private var vm: CategoriesViewModel
    @State private var kind: CategoryKind = .expense
    @State private var showAdd = false
    @State private var editing: Category?
    @State private var pendingDelete: Category?

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: CategoriesViewModel(store: env.store))
    }

    var body: some View {
        List {
            Picker("Type", selection: $kind) {
                ForEach(CategoryKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            ForEach(vm.categories(of: kind)) { c in
                Button { editing = c } label: {
                    HStack(spacing: 12) {
                        IconBadge(systemName: c.iconName, colorHex: c.colorHex)
                        VStack(alignment: .leading) {
                            Text(c.name)
                            if !c.subcategories.isEmpty {
                                Text(c.subcategories.sorted { $0.sortOrder < $1.sortOrder }.map(\.name).joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { pendingDelete = c } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Label("Add Category", systemImage: "plus") }
                    .accessibilityIdentifier("addCategoryButton")
            }
        }
        .sheet(isPresented: $showAdd) { CategoryFormView(env: env, kind: kind) }
        .sheet(item: $editing) { CategoryFormView(env: env, editing: $0) }
        .confirmationDialog("Delete this category?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Delete Category", role: .destructive) {
                if let c = pendingDelete { vm.delete(c) }
                pendingDelete = nil
            }
        } message: {
            Text("Its transactions are kept as Uncategorized. Budgets for this category are deleted.")
        }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct CategoryFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: CategoryFormViewModel

    init(env: AppEnvironment, editing: Category? = nil, kind: CategoryKind = .expense) {
        self.env = env
        _vm = State(initialValue: CategoryFormViewModel(store: env.store, editing: editing, kind: kind))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $vm.name).accessibilityIdentifier("categoryNameField")
                    Picker("Type", selection: $vm.kind) {
                        ForEach(CategoryKind.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Icon") { IconPicker(selection: $vm.iconName) }
                Section("Color") { SwatchPicker(selection: $vm.colorHex) }
                Section("Subcategories") {
                    ForEach(vm.subcategoryNames, id: \.self) { Text($0) }
                        .onDelete { vm.subcategoryNames.remove(atOffsets: $0) }
                    HStack {
                        TextField("Add subcategory", text: $vm.newSubcategory)
                            .onSubmit { vm.addSubcategory() }
                        Button("Add") { vm.addSubcategory() }.disabled(vm.newSubcategory.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle(vm.editing == nil ? "New Category" : "Edit Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveCategoryButton")
                }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}
