/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 * All rights reserved.
 *
 * This source code is licensed under the license found in the
 * LICENSE file in the root directory of this source tree.
 */

//
// NonStreamView.swift
//
// Default screen to show getting started tips after app connection
// Initiates streaming
//

import MWDATCamera
import MWDATCore
import SwiftUI

struct NonStreamView: View {
  @ObservedObject var viewModel: StreamSessionViewModel
  @ObservedObject var wearablesVM: WearablesViewModel
  @State private var sheetHeight: CGFloat = 300
  @State private var showSettings = false

  var body: some View {
    ZStack {
      Color.black.edgesIgnoringSafeArea(.all)

      VStack {
        HStack {
          Spacer()
          Menu {
            Button("Настройки") {
              showSettings = true
            }
            Button("Отключить очки", role: .destructive) {
              wearablesVM.disconnectGlasses()
            }
            .disabled(wearablesVM.registrationState != .registered)
          } label: {
            Image(systemName: "gearshape")
              .resizable()
              .aspectRatio(contentMode: .fit)
              .foregroundColor(.white)
              .frame(width: 24, height: 24)
          }
        }

        Spacer()

        VStack(spacing: 12) {
          Image(.cameraAccessIcon)
            .resizable()
            .renderingMode(.template)
            .foregroundColor(.white)
            .aspectRatio(contentMode: .fit)
            .frame(width: 120)

          Text("Камера очков Ray-Ban Meta")
            .font(.system(size: 20, weight: .semibold))
            .foregroundColor(.white)

          Text("Наденьте очки (раскройте дужки) и нажмите «Начать стрим», чтобы включить зрение и голосовой ИИ.")
            .font(.system(size: 15))
            .multilineTextAlignment(.center)
            .foregroundColor(.white)
        }
        .padding(.horizontal, 12)

        Spacer()

        HStack(spacing: 8) {
          Image(systemName: "hourglass")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .foregroundColor(.white.opacity(0.7))
            .frame(width: 16, height: 16)

          Text("Ожидание активных очков (наденьте их)")
            .font(.system(size: 14))
            .foregroundColor(.white.opacity(0.7))
        }
        .padding(.bottom, 12)
        .opacity(viewModel.hasActiveDevice ? 0 : 1)

        // Resolution picker (glasses mode only)
        VStack(spacing: 4) {
          Text("Качество видеопотока")
            .font(.system(size: 13))
            .foregroundColor(.white.opacity(0.6))
          Picker("Качество", selection: Binding(
            get: { viewModel.selectedResolution },
            set: { viewModel.updateResolution($0) }
          )) {
            Text("Низкое").tag(StreamingResolution.low)
            Text("Среднее").tag(StreamingResolution.medium)
            Text("Высокое").tag(StreamingResolution.high)
          }
          .pickerStyle(.segmented)
          Text(viewModel.resolutionLabel)
            .font(.system(size: 12, design: .monospaced))
            .foregroundColor(.white.opacity(0.4))
        }
        .padding(.bottom, 12)

        CustomButton(
          title: "🎙️ Только голос (без камеры и LED)",
          style: .secondary,
          isDisabled: false
        ) {
          SettingsManager.shared.captureSource = .voiceOnly
        }

        CustomButton(
          title: "Переключить на камеру iPhone",
          style: .secondary,
          isDisabled: false
        ) {
          SettingsManager.shared.captureSource = .iPhoneCamera
        }

        CustomButton(
          title: "Начать стрим",
          style: .primary,
          isDisabled: !viewModel.hasActiveDevice
        ) {
          Task {
            await viewModel.handleStartStreaming()
          }
        }
      }
      .padding(.all, 24)
    }
    .sheet(isPresented: $showSettings) {
      SettingsView()
    }
    .sheet(isPresented: $wearablesVM.showGettingStartedSheet) {
      if #available(iOS 16.0, *) {
        GettingStartedSheetView(height: $sheetHeight)
          .presentationDetents([.height(sheetHeight)])
          .presentationDragIndicator(.visible)
      } else {
        GettingStartedSheetView(height: $sheetHeight)
      }
    }
  }
}

struct GettingStartedSheetView: View {
  @Environment(\.dismiss) var dismiss
  @Binding var height: CGFloat

  var body: some View {
    VStack(spacing: 24) {
      Text("Начало работы")
        .font(.system(size: 18, weight: .semibold))
        .foregroundColor(.primary)

      VStack(spacing: 12) {
        TipItemView(
          resource: .videoIcon,
          text: "Разрешите доступ к камере очков в приложении Meta AI."
        )
        TipItemView(
          resource: .tapIcon,
          text: "Делайте снимки кнопкой камеры на экране или просите ИИ прочитать мелкий текст."
        )
        TipItemView(
          resource: .smartGlassesIcon,
          text: "Светодиод на очках показывает окружающим, что камера активна."
        )
      }
      .padding(.bottom, 16)

      CustomButton(
        title: "Продолжить",
        style: .primary,
        isDisabled: false
      ) {
        dismiss()
      }
    }
    .padding(.all, 24)
    .background(
      GeometryReader { geo -> Color in
        DispatchQueue.main.async {
          height = geo.size.height
        }
        return Color.clear
      }
    )
  }
}

struct TipItemView: View {
  let resource: ImageResource
  let text: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(resource)
        .resizable()
        .renderingMode(.template)
        .foregroundColor(.primary)
        .aspectRatio(contentMode: .fit)
        .frame(width: 24)
        .padding(.leading, 4)
        .padding(.top, 4)

      Text(text)
        .font(.system(size: 15))
        .foregroundColor(.primary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
