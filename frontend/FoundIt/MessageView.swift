//
//  MessageView.swift
//  FoundIt
//
//  Created by Rosita on 22/11/26.
//

import Foundation

import SwiftUI

struct MessageView: View {
    let names = ["name1", "name2", "name3"]
    var body: some View {
        NavigationStack{
            VStack(alignment:.leading, spacing: 20){
                Text("Message")
                    .font(.title.bold())
                    .foregroundStyle(.primary)
                    .padding()
                ForEach(names, id:\.self){ names in
                    HStack(spacing: 12){
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 50))
                            .foregroundStyle(Theme.primary)
                        VStack(alignment: .leading){
                            Text(names)
                                .font(.headline)
                            Text("hiii")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.systemBackground),
                                in: RoundedRectangle(cornerRadius: 16))
                    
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
                .background(Color(.systemGroupedBackground))
        }
    }
}



#Preview {
    MessageView()
}
