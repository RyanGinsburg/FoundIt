//
//  FoundItApp.swift
//  FoundIt
//
//  Created by Rosita on 22/11/26.
//

import SwiftUI

@main
struct FoundItApp: App {
    @State private var auth = AuthManager()

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.isLoggedIn {
                    MainTabView()
                } else {
                    LoginView()
                }
            }
            .animation(.default, value: auth.isLoggedIn)
            .environment(auth)
            .preferredColorScheme(.dark)   // the design is dark-only
            .tint(Theme.primary)
        }
    }
}
