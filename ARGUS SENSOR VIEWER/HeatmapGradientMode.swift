//==============================
//  HeatmapGradientMode.swift
//==============================

import Foundation

enum HeatmapGradientMode: Int, CaseIterable {
  case blueGreenRed   // close → mid → far
  case redBlueGreen   // close → mid → far

  var label: String {
    switch self {
    case .blueGreenRed: return "B→G→R (Close→Far)"
    case .redBlueGreen: return "R→B→G (Close→Far)"
    }
  }
}
