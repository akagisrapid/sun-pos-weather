import CoreLocation
import MapKit
import SwiftUI
import WidgetKit

// アプリ本体ターゲット用

// MARK: - Model

@MainActor
@Observable
final class ForecastSettingsModel: NSObject, CLLocationManagerDelegate {
    var settings = SharedStore.loadSettings()
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var currentLocation: CLLocation?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        authorization = manager.authorizationStatus
    }

    /// 設定を保存してウィジェットを更新
    func save() {
        SharedStore.saveSettings(settings)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    /// アプリ表示時に呼ぶ:現在地を取ってウィジェット用に保存
    func refreshLocation() {
        guard authorization == .authorizedWhenInUse || authorization == .authorizedAlways else { return }
        manager.requestLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            self.refreshLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        SharedStore.saveLastLocation(loc)
        Task { @MainActor in
            self.currentLocation = loc
            if self.settings.source == .current {
                WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Settings View

struct ForecastSettingsView: View {
    @State private var model = ForecastSettingsModel()
    @State private var showingSearch = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section("予報する地点") {
                Picker("地点", selection: $model.settings.source) {
                    Text("現在地").tag(ForecastLocationSource.current)
                    Text("指定した地点").tag(ForecastLocationSource.fixed)
                }
                .pickerStyle(.segmented)

                switch model.settings.source {
                case .current: currentLocationRows
                case .fixed:   fixedPlaceRows
                }
            }

            Section {
                Picker("判定方法", selection: $model.settings.method) {
                    ForEach(JudgeMethod.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("判定方法")
            } footer: {
                Text(methodDescription)
            }

            Section {
                TextField("当駅", text: $model.settings.stationName)
            } header: {
                Text("駅名")
            } footer: {
                Text("「\(displayName)中心20Km圏内−10時間後の予報です」と表示されます")
            }
        }
        .navigationTitle("駅の天気予報")
        .onChange(of: model.settings) { model.save() }
        .onAppear { model.refreshLocation() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshLocation() }
        }
        .sheet(isPresented: $showingSearch) {
            PlaceSearchView { place in
                model.settings.place = place
                // 駅を選んだら駅名も自動で入れる
                if place.name.hasSuffix("駅") { model.settings.stationName = place.name }
            }
        }
    }

    private var methodDescription: String {
        switch model.settings.method {
        case .trend:
            "過去3時間の気圧の変化から予測します。実際の駅の天気予報と同じ方式です。"
        case .forecast:
            "WeatherKitの10時間後の予報気圧と現在の気圧を比べて判定します。変化量方式より当たりやすくなります。"
        }
    }

    private var displayName: String {
        model.settings.stationName.isEmpty ? "当駅" : model.settings.stationName
    }

    @ViewBuilder
    private var currentLocationRows: some View {
        switch model.authorization {
        case .notDetermined:
            Button("位置情報の利用を許可する") { model.requestAuthorization() }
        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 6) {
                Label("位置情報がオフになっています", systemImage: "location.slash")
                    .foregroundStyle(.red)
                Button("設定を開く") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        default:
            if let loc = model.currentLocation {
                Map(initialPosition: .region(.init(center: loc.coordinate,
                                                   latitudinalMeters: 40_000,
                                                   longitudinalMeters: 40_000))) {
                    UserAnnotation()
                    MapCircle(center: loc.coordinate, radius: 20_000)
                        .foregroundStyle(.orange.opacity(0.15))
                        .stroke(.orange, lineWidth: 1)
                }
                .frame(height: 180)
                .listRowInsets(EdgeInsets())
            } else {
                Label("現在地を取得中…", systemImage: "location")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var fixedPlaceRows: some View {
        Button {
            showingSearch = true
        } label: {
            LabeledContent("場所", value: model.settings.place?.name ?? "未設定")
        }
        .tint(.primary)

        if let place = model.settings.place {
            Map(initialPosition: .region(.init(center: place.coordinate,
                                               latitudinalMeters: 40_000,
                                               longitudinalMeters: 40_000))) {
                Marker(place.name, coordinate: place.coordinate)
                MapCircle(center: place.coordinate, radius: 20_000)
                    .foregroundStyle(.orange.opacity(0.15))
                    .stroke(.orange, lineWidth: 1)
            }
            .frame(height: 180)
            .listRowInsets(EdgeInsets())
            .id(place)   // 場所変更時に地図を作り直す
        }
    }
}

extension SavedPlace: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(latitude); hasher.combine(longitude)
    }
}

// MARK: - 場所検索

@MainActor
@Observable
final class PlaceSearcher: NSObject, MKLocalSearchCompleterDelegate {
    var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ query: String) {
        if query.isEmpty { results = [] } else { completer.queryFragment = query }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { self.results = completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    func resolve(_ completion: MKLocalSearchCompletion) async -> SavedPlace? {
        let request = MKLocalSearch.Request(completion: completion)
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let coord = item.placemark.coordinate   // iOS 26以降のみなら item.location.coordinate
        return SavedPlace(name: item.name ?? completion.title,
                          latitude: coord.latitude, longitude: coord.longitude)
    }
}

struct PlaceSearchView: View {
    let onSelect: (SavedPlace) -> Void

    @State private var searcher = PlaceSearcher()
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(searcher.results, id: \.self) { item in
                Button {
                    Task {
                        if let place = await searcher.resolve(item) {
                            onSelect(place)
                            dismiss()
                        }
                    }
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.title).foregroundStyle(.primary)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "駅名・地名で検索")
            .onChange(of: query) { _, q in searcher.update(q) }
            .navigationTitle("地点を選択")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
    }
}
