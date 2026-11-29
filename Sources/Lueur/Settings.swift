import SwiftUI

/// Réglages (⌘,): the background sound and how it gives way to your music.
struct SettingsView: View {
    @Bindable var noise: Noise
    @Bindable var music: Music

    var body: some View {
        Form {
            Section {
                Toggle("Bruit de fond", isOn: Binding(get: { noise.on }, set: { noise.set(on: $0) }))
                Picker("Ambiance", selection: $noise.kind) {
                    ForEach(NoiseKind.allCases) { Text($0.label.capitalized).tag($0) }
                }
                Text(noise.kind.detail).font(.type(11.5)).foregroundStyle(.secondary)
                LabeledContent("Volume") {
                    Slider(value: $noise.volume, in: 0.05...1)
                }
            } header: {
                Text("Fond sonore").font(.type(12, bold: true))
            }

            Section {
                Toggle("Baisser le bruit quand de la musique joue", isOn: $noise.duckWithMusic)
                LabeledContent("Pendant la musique") {
                    HStack {
                        Slider(value: $noise.duckLevel, in: 0...0.8)
                        Text("\(Int((noise.duckLevel * 100).rounded())) %")
                            .font(.type(12)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(!noise.duckWithMusic)
                Toggle("Afficher le morceau en bas et sur le rail", isOn: $music.visible)
            } header: {
                Text("Musique").font(.type(12, bold: true))
            } footer: {
                Text("Quand Spotify ou Musique joue, le bruit de fond reste là, mais descend doucement à ce niveau ; il remonte à la pause.")
                    .font(.type(11)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .font(.type(13))
        .tint(.lamp)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .scrollDisabled(true)
    }
}
