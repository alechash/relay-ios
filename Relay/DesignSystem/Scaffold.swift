import SwiftUI

// Screen and sheet scaffolds, so every screen has the same background, margins and rhythm.

/// A scrolling canvas screen: 20-pt page margins, 32-pt gaps between sections (DESIGN.md § Space).
struct ScreenScroll<Content: View>: View {
    var spacing: CGFloat = Theme.Space.xxl
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, Theme.Space.page)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas.ignoresSafeArea())
    }
}

/// A titled group: header then content (usually a `surfaceCard`).
struct ScreenSection<Content: View>: View {
    let title: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader(title: title, detail: detail, actionTitle: actionTitle, action: action)
            content()
        }
    }
}

extension View {
    /// Cancel / confirm toolbar for sheets and pushed forms, with a spinner while saving.
    /// Pass `onCancel: nil` for a form pushed inside a sheet (the back button cancels).
    func formToolbar(confirm: String, isSaving: Bool, canSave: Bool, onCancel: (() -> Void)?, onConfirm: @escaping () -> Void) -> some View {
        toolbar {
            if let onCancel {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button(confirm, action: onConfirm)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
        }
    }
}
