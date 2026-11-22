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
                    .padding(.leading,25)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "person.circle.fill")
                        .font(.system(size: 100))
                }
            .padding(.vertical,30)
            HStack{
                Text("Username:")
                    .font(.headline)
                    .foregroundStyle(.primary)
                TextField("Enter your username", text:$username)
                    
            }
            .padding(.horizontal,20)
            HStack{
                Text("Email:")
                    .font(.headline)
                    .foregroundStyle(.primary)
                TextField("Enter your email", text:$email)
                    
            }
            .padding(.horizontal,20)
            HStack{
                VStack{
                    Text("Lost")
                        .font(.title2.bold())
                        .padding(.vertical, 10)
                    Text("\(lostCount)")
                        .font(.title2)
                }
                .frame(maxWidth: .infinity)
                
                VStack{
                    Text("Found")
                        .font(.title2.bold())
                        .padding(.vertical, 10)
                    Text("\(foundCount)")
                        .font(.title2)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical,30)
            
            Spacer()
        }
    }
}

#Preview {
    AccountView()
}
