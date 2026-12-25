import SwiftUI

/// Pantalla de My Music Plus: qué incluye, precios, códigos y restaurar compras
struct PlusView: View {
    @Environment(\.dismiss) private var dismiss
    private var plus: PlusStore { .shared }

    private static let features: [(icon: String, color: Color, title: String, text: String)] = [
        ("paintbrush.fill", .pink, "Todos los diseños", "Diseños 1 a 4, fondos de color y tus propios diseños sin límite."),
        ("calendar", .purple, "Todos tus resúmenes", "Vuelve a cualquier semana, mes o año pasado, con sus canciones."),
        ("slider.vertical.3", .indigo, "Sonido a tu gusto", "Fundido entre canciones, ecualizador, volumen igualado, velocidad y tono."),
        ("wand.and.stars", .blue, "Organización avanzada", "Listas inteligentes, varias colas, playlists que se ordenan solas y editar muchas etiquetas a la vez."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(PlusBadge.gradient)
                        Text(verbatim: "My Music Plus").font(.largeTitle.weight(.heavy))
                        Text(plus.isPlus ? "Ya tienes Plus. ¡Gracias!" : "Tu música, del todo a tu manera.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Self.features, id: \.title) { f in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: f.icon)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(f.color)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ui: f.title).font(.headline)
                                    Text(ui: f.text).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    if !plus.isPlus { offers }

                    VStack(spacing: 14) {
                        Button("Canjear código") { Task { await plus.redeemCode() } }
                        Button("Restaurar compras") { Task { await plus.restore() } }
                        if plus.purchasedID == PlusStore.monthlyID {
                            Button("Gestionar suscripción") { Task { await plus.manageSubscription() } }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(plus.working)

                    VStack(spacing: 6) {
                        Text("La opción mensual se renueva sola hasta que la canceles en los ajustes de tu cuenta de Apple. La de por vida se paga una sola vez.")
                        Link("Condiciones de uso", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        Link("Política de privacidad", destination: URL(string: AboutView.privacyURL)!)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 30)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text("Cerrar"))
                }
            }
        }
        .tint(.purple)
        .task { await plus.loadProducts() }
        .alert(plus.message ?? "", isPresented: Binding(
            get: { plus.message != nil }, set: { if !$0 { plus.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .onChange(of: plus.isPlus) { _, on in if on { dismiss() } }
    }

    private var offers: some View {
        VStack(spacing: 12) {
            Button { Task { await plus.buy(plus.lifetime) } } label: {
                offerRow(title: "Para siempre", detail: "Un solo pago", price: plus.lifetimePrice)
                    .foregroundStyle(.white)
                    .background(PlusBadge.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Button { Task { await plus.buy(plus.monthly) } } label: {
                offerRow(title: "Mensual", detail: plus.hasTrial ? "Con prueba gratis" : "Cancela cuando quieras",
                         price: loc("%@ al mes", plus.monthlyPrice))
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .disabled(plus.working)
        .opacity(plus.working ? 0.6 : 1)
    }

    private func offerRow(title: String, detail: String, price: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(ui: title).font(.headline)
                Text(ui: detail).font(.caption).opacity(0.8)
            }
            Spacer()
            Text(verbatim: price).font(.headline)
        }
        .padding(16)
        .contentShape(Rectangle())
    }
}

/// Etiqueta "PLUS" junto a lo que es de pago (no sale si ya tienes Plus)
struct PlusBadge: View {
    static let gradient = LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing)

    var body: some View {
        if !PlusStore.shared.isPlus {
            Text(verbatim: "PLUS")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Self.gradient, in: Capsule())
                .fixedSize()
        }
    }
}

/// Sin Plus, el ajuste se ve pero al tocarlo se abre la pantalla de Plus
private struct PlusLocked: ViewModifier {
    func body(content: Content) -> some View {
        let locked = !PlusStore.shared.isPlus
        content
            .disabled(locked)
            .overlay {
                if locked {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { PlusStore.shared.presentPaywall() }
                }
            }
    }
}

extension View {
    func plusLocked() -> some View { modifier(PlusLocked()) }
}

/// Ajustes › Información: versión, Plus, redes y contacto
struct AboutView: View {
    private var plus: PlusStore { .shared }

    /// Redes de la app. Para añadir otra basta con una línea más
    private static let networks: [(name: String, handle: String, icon: String, url: String)] = [
        ("X", "@mymusicoffline", "at", "https://x.com/mymusicoffline"),
    ]
    private static let email = "nouapps.studio@gmail.com"
    private static let webURL = "https://nouappsbcn.github.io/mymusic/"
    static let privacyURL = "https://nouappsbcn.github.io/mymusic/privacy.html"

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image("Logo")
                        .resizable()
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                    Text(verbatim: "My Music").font(.title2.bold())
                    Text(verbatim: loc("Versión %@", version)).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                Button { plus.presentPaywall() } label: {
                    HStack {
                        SettingLabel(title: "My Music Plus", icon: "sparkles", color: .purple)
                        Spacer()
                        Text(plus.isPlus ? "Activado" : "Ver qué incluye").foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
                if plus.isCreator {
                    Toggle("Ver la app como sin Plus", isOn: Binding(
                        get: { plus.simulateFree }, set: { plus.simulateFree = $0 }))
                }
            } header: {
                Text(verbatim: "Plus")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: loc("Escuchar tu música es gratis. Plus cuesta %@ al mes o %@ para siempre, y añade más diseños, tus resúmenes pasados, ecualizador, fundido y organización avanzada.",
                                       plus.monthlyPrice, plus.lifetimePrice))
                    if plus.isCreator {
                        Text("Lo de ver la app sin Plus solo te sale a ti, para probarla como la verá la gente.")
                    }
                }
            }

            Section("Redes y contacto") {
                link(title: "Web y ayuda", value: "nouappsbcn.github.io/mymusic", icon: "globe", color: .purple, url: Self.webURL)
                ForEach(Self.networks, id: \.url) { n in
                    link(title: n.name, value: n.handle, icon: n.icon, color: .black, url: n.url)
                }
                link(title: "Correo", value: Self.email, icon: "envelope.fill", color: .blue, url: "mailto:" + Self.email)
                link(title: "Política de privacidad", value: "", icon: "hand.raised.fill", color: .green, url: Self.privacyURL)
            }

            Section {
                Text(verbatim: "Nou Apps · Barcelona")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Información")
        .navigationBarTitleDisplayMode(.inline)
        .swipeBackEnabled()
    }

    private func link(title: String, value: String, icon: String, color: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                SettingLabel(title: title, icon: icon, color: color)
                Spacer()
                Text(verbatim: value).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(.primary)
    }
}
