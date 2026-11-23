//
//  logInView.swift
//  FoundIt
//
//  Created by Rosita on 22/11/26.
//

import Foundation

import SwiftUI

struct loginView: View {
    @State var email = ""
    @State var password = ""
    @State var rememberMe = false
    @State var isSignUp = false
    var body: some View {
        NavigationStack{
            VStack{
                Image(systemName: "magnifyingglass.circle.fill")
                    .font(.system(size: 50))
                Text("Found It")
                    .font(.title.bold())
                    .foregroundStyle(.primary)
                    .padding(.horizontal)

                Text("Welcome!")
                    .font(.headline)
                    .padding(.bottom,30)

                HStack{
                    Text("Email")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    TextField("Enter your email", text:$email)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.emailAddress)
                }
                .padding(.horizontal,20)
                HStack{
                    Text("Password:")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    SecureField("Enter your password", text:$password)
                        .textFieldStyle(.roundedBorder)
                }
                .padding(.horizontal,20)
                Toggle ("Remember Me", isOn: $rememberMe)
                    .padding(.horizontal,20)
                Button(isSignUp ? "Sign Up" : "Sign In") {
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)
                Button() {
                    isSignUp.toggle()
                    } label: {
                        Text(isSignUp
                             ? "Already have an account? Sign In"
                             : "Don't have an account? Sign Up")
                        //not sure yet
                }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.vertical,30)
            Spacer()
        }
    }
}

#Preview{
    loginView()
}
