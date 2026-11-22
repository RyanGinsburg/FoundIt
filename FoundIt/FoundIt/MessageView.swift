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
                    .padding(.leading,25)
                ForEach(names, id:\.self){ names in
                    HStack(spacing: 12){
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 50
                                         ))
                        VStack(alignment: .leading){
                            Text(names)
                                .font(.headline)
                            Text("hiii")
                                .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal,20)

                }
            }
            .padding(.vertical,30)
            Spacer()

        }
    }
}

#Preview {
    MessageView()
}
