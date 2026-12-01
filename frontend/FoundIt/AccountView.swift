//
//  AccountView.swift
//  FoundIt
//
//  Created by Rosita on 22/11/26.
//

import Foundation

import SwiftUI

struct AccountView: View {
    @State var username = ""
    @State var email = ""
    @State var lostCount = 5
    @State var foundCount = 3
    var body: some View {
        NavigationStack{
            VStack(spacing: 20){
                Text("Account")
                    .font(.title.bold())
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "person.circle.fill")
                    .font(.system(size: 100))
                    .foregroundStyle(Theme.primary)
                
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Username")
                            .font(.subheadline.weight(.semibold))
                        TextField("Enter your username", text: $username)
                        .padding(14)
                        .background(Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12)
                            )
                    }
                    //.padding()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Email")
                            .font(.subheadline.weight(.semibold))

                        TextField("Enter your email", text: $email)
                            .padding(14)
                            .background(
                                Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                    }
                    //.padding()
                }
                .padding(16)
                .background(
                    Color(.systemBackground),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                

                

                HStack(spacing: 12) {
                    VStack(spacing: 8) {
                        Text("Lost")
                            .font(.headline)

                        Text("\(lostCount)")
                            .font(.title.bold())
                            .foregroundStyle(Theme.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(
                        Color(.systemBackground),
                        in: RoundedRectangle(cornerRadius: 16)
                    )

                    VStack(spacing: 8) {
                        Text("Found")
                            .font(.headline)

                        Text("\(foundCount)")
                            .font(.title.bold())
                            .foregroundStyle(Theme.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(
                        Color(.systemBackground),
                        in: RoundedRectangle(cornerRadius: 16)
                    )
                }
                Spacer()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        LogoMark(size: 30)

                        Text("FoundIt")
                            .font(.system(.title3,
                                          design: .rounded,
                                          weight: .heavy))
                            .foregroundStyle(Theme.primary)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))

        }
        
    }
}

#Preview {
    AccountView()
}
