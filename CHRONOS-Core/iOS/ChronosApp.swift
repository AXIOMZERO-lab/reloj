import SwiftUI

@main
struct ChronosApp: App {
    @StateObject private var link = PhoneLink()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Image(systemName: "applewatch")
                            .font(.system(size: 32))
                        VStack(alignment: .leading) {
                            Text("Apple Watch").font(.headline)
                            Text(link.status)
                                .font(.subheadline)
                                .foregroundStyle(link.reachable ? Color.green : Color.secondary)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))

                    Text("Pings recibidos").font(.headline)
                    if link.log.isEmpty {
                        Text("Envía un ping desde CHRONOS en el reloj.")
                            .foregroundStyle(.secondary)
                        Spacer()
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(link.log.enumerated()), id: \.offset) { entry in
                                    Text(entry.element)
                                        .font(.system(.body, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                .padding()
                .navigationTitle("CHRONOS")
            }
        }
    }
}
