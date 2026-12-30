//
//  SettingsForm.swift
//  Player
//
//  What every settings page is made of.
//

import SwiftUI

/// A page of settings, in the light of the song.
struct SettingsFormContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View { Form { content() }.playerFormPage() }
}

/// A group of settings, with a title over it and an explanation under it.
struct SettingsFormSection<Content: View, Footer: View>: View {
    private let header: LocalizedStringKey?
    private let content: Content
    private let footer: Footer

    init(_ header: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.header = header
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        Section {
            content
        } header: {
            if let header { Text(header) }
        } footer: {
            footer
        }
        .listRowBackground(Color.playerCard)
    }
}

extension SettingsFormSection where Footer == EmptyView {
    init(_ header: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.init(header, content: content) { EmptyView() }
    }
}

extension SettingsFormSection where Footer == Text {
    init(_ header: LocalizedStringKey? = nil, footer: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(header, content: content) { Text(footer) }
    }
}
