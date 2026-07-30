import SwiftUI
import Vision
import UIKit
import UniformTypeIdentifiers
import PhotosUI

// MARK: - Customer Profiles List

struct CustomerProfilesView: View {
    @State private var customerStore = CustomerStore.shared
    @State private var searchText = ""
    @State private var showAddCustomer = false

    private var filteredCustomers: [CustomerProfile] {
        if searchText.isEmpty { return customerStore.customers }
        let query = searchText.lowercased()
        return customerStore.customers.filter {
            $0.name.lowercased().contains(query) ||
            $0.phone.contains(query) ||
            $0.email.lowercased().contains(query) ||
            $0.address.lowercased().contains(query)
        }
    }

    var body: some View {
        List {
            if filteredCustomers.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "person.crop.rectangle.stack")
                        .font(.system(size: 44))
                        .foregroundStyle(.tertiary)
                    Text(searchText.isEmpty ? "No customer profiles yet" : "No matching customers")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if searchText.isEmpty {
                        Text("Create profiles from New Leads or add manually")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowBackground(Color.clear)
            } else {
                ForEach(filteredCustomers) { customer in
                    NavigationLink {
                        CustomerDetailView(customer: customer)
                    } label: {
                        CustomerRow(customer: customer)
                    }
                }
                .onDelete { indexSet in
                    for i in indexSet {
                        customerStore.delete(filteredCustomers[i])
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search customers")
        .navigationTitle("Customer Profiles")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddCustomer = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showAddCustomer) {
            NavigationStack {
                AddCustomerView()
            }
        }
    }
}

// MARK: - Customer Row

struct CustomerRow: View {
    let customer: CustomerProfile
    @State private var customerStore = CustomerStore.shared
    @State private var bidsStore = BidsStore.shared

    private var jobTotal: Double {
        customer.linkedBidIDs.compactMap { bidID in
            bidsStore.bids.first { $0.id == bidID }?.grandTotal
        }.reduce(0, +)
    }

    private var totalPaid: Double {
        customerStore.totalPayments(for: customer.id)
    }

    private var remaining: Double {
        max(jobTotal - totalPaid, 0)
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.orange.opacity(0.15))
                    .frame(width: 44, height: 44)
                Text(customer.name.prefix(1).uppercased())
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.orange)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(customer.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                if !customer.phone.isEmpty {
                    Text(customer.phone)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if jobTotal > 0 {
                        if remaining > 0 {
                            Label(String(format: "$%.0f left", remaining), systemImage: "exclamationmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        } else {
                            Label("Paid", systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    }
                    if !customer.linkedBidIDs.isEmpty {
                        Label("\(customer.linkedBidIDs.count) bid\(customer.linkedBidIDs.count == 1 ? "" : "s")", systemImage: "doc.text.fill")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                    }
                    Text(customer.source)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Customer Detail View

struct CustomerDetailView: View {
    @State var customer: CustomerProfile
    @State private var customerStore = CustomerStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var showEditSheet = false
    @State private var showAddPayment = false
    @State private var showAddDocument = false
    @State private var viewingCheckImage: UIImage?
    @State private var showCheckImage = false
    @State private var viewingDocument: CustomerDocument?
    @State private var showDocumentViewer = false
    @State private var showLinkBid = false
    @State private var auth = AuthManager.shared
    @State private var photoStore = PhotoStore.shared
    @State private var showAddGalleryPhoto = false
    @State private var galleryName = ""
    @State private var gallerySelectedItems: [PhotosPickerItem] = []
    @State private var galleryPhotos: [ProjectGalleryPhoto] = []
    @State private var bidPhotoTarget: (bidID: UUID, type: String)? = nil
    @State private var showBidCamera = false
    @State private var bidPhotoPickerItems: [PhotosPickerItem] = []

    private var linkedBids: [SavedBid] {
        customer.linkedBidIDs.compactMap { bidID in
            bidsStore.bids.first { $0.id == bidID }
        }
    }

    private var jobTotal: Double {
        linkedBids.reduce(0) { $0 + $1.grandTotal }
    }

    private var totalPaid: Double {
        customerStore.totalPayments(for: customer.id)
    }

    private var remaining: Double {
        max(jobTotal - totalPaid, 0)
    }

    var body: some View {
        List {
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: - CREW SECTIONS (visible to everyone)
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            // Contact Info
            Section("Contact Information") {
                if !customer.phone.isEmpty {
                    PhoneActionButtons(phone: customer.phone, style: .row)
                }
                if !customer.email.isEmpty {
                    HStack {
                        Label("Email", systemImage: "envelope.fill")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(customer.email) {
                            if let url = URL(string: "mailto:\(customer.email)") {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }
                if !customer.address.isEmpty {
                    Button {
                        openAddressInMaps(customer.address)
                    } label: {
                        HStack {
                            Label("Address", systemImage: "mappin.circle.fill")
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 4) {
                                Image(systemName: "map.fill")
                                    .font(.caption)
                                Text(customer.address)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                            .foregroundStyle(.blue)
                        }
                    }
                }
                HStack {
                    Label("Source", systemImage: "tag.fill")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(customer.source)
                        .font(.subheadline)
                }
                HStack {
                    Label("Created", systemImage: "calendar")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(customer.createdDate.formatted(date: .abbreviated, time: .omitted))
                        .font(.subheadline)
                }
            }

            if !customer.notes.isEmpty {
                Section("Notes") {
                    Text(customer.notes)
                        .font(.subheadline)
                }
            }

            // Project Gallery — crew section
            Section {
                if galleryPhotos.isEmpty {
                    HStack {
                        Image(systemName: "camera")
                            .foregroundStyle(.tertiary)
                        Text("No project photos yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(galleryPhotos) { photo in
                        HStack(spacing: 12) {
                            if let img = photo.thumbnail {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 50, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            } else {
                                Image(systemName: "photo")
                                    .font(.title3)
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 50, height: 50)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(photo.name)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(photo.fenceCategory)
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                                Text(photo.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for i in indexSet {
                            let photo = galleryPhotos[i]
                            ProjectGalleryStore.shared.deletePhoto(photo)
                        }
                        loadGalleryPhotos()
                    }
                }

                Button {
                    showAddGalleryPhoto = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Add Project Photos")
                            .foregroundStyle(Theme.orange)
                    }
                    .font(.subheadline)
                }
            } header: {
                HStack(spacing: 6) {
                    Image(systemName: "camera.fill")
                        .foregroundStyle(Theme.orange)
                    Text("Project Gallery")
                }
            }

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: - ADMIN SECTIONS (lead only)
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            if auth.currentRole == .lead {

            // Job Status — per-bid breakdown
            if !linkedBids.isEmpty {
                Section {
                    ForEach(linkedBids) { bid in
                        let bidPayments = customerStore.payments(for: customer.id).filter { $0.bidID == bid.id }
                        let bidPaid = bidPayments.reduce(0) { $0 + $1.amount }
                        let bidRemaining = max(bid.grandTotal - bidPaid, 0)

                        VStack(spacing: 10) {
                            // Bid header: description + status
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bid.fenceDescription)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .lineLimit(2)
                                    Text(bid.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                HStack(spacing: 4) {
                                    Image(systemName: bid.status.icon)
                                        .font(.caption2)
                                    Text(bid.status.rawValue)
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                }
                                .foregroundStyle(bid.status.color)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(bid.status.color.opacity(0.12))
                                .clipShape(Capsule())
                            }

                            // Progress bar
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(Color.gray.opacity(0.15))
                                        .frame(height: 8)
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(bidRemaining <= 0 ? .green : Theme.orange)
                                        .frame(width: geo.size.width * min(bidPaid / max(bid.grandTotal, 1), 1.0), height: 8)
                                }
                            }
                            .frame(height: 8)

                            // Amounts row
                            HStack(spacing: 0) {
                                VStack(spacing: 2) {
                                    Text("Total")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", bid.grandTotal))
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 2) {
                                    Text("Paid")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", bidPaid))
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.green)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 2) {
                                    Text("Remaining")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", bidRemaining))
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(bidRemaining > 0 ? .red : .green)
                                }
                                .frame(maxWidth: .infinity)
                            }

                            if bidRemaining <= 0 && bid.grandTotal > 0 {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption2)
                                    Text("PAID IN FULL")
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                }
                                .foregroundStyle(.green)
                            }

                            // Before / After Photos
                            BidBeforeAfterPhotosView(bid: bid, bidsStore: bidsStore)
                        }
                        .padding(.vertical, 6)
                    }

                    // Overall summary
                    if linkedBids.count > 1 {
                        VStack(spacing: 8) {
                            Divider()
                            HStack(spacing: 0) {
                                VStack(spacing: 2) {
                                    Text("All Jobs")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", jobTotal))
                                        .font(.caption)
                                        .fontWeight(.bold)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 2) {
                                    Text("Total Paid")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", totalPaid))
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.green)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 2) {
                                    Text("Total Due")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(String(format: "$%.2f", remaining))
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundStyle(remaining > 0 ? .red : .green)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.bar.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Job Status")
                    }
                }
            }

            // Payments
            let payments = customerStore.payments(for: customer.id)
            Section {
                if payments.isEmpty {
                    HStack {
                        Image(systemName: "dollarsign.circle")
                            .foregroundStyle(.tertiary)
                        Text("No payments recorded")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(payments) { payment in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                HStack(spacing: 6) {
                                    Image(systemName: paymentIcon(for: payment.method))
                                        .foregroundStyle(Theme.orange)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(payment.method)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        Text(payment.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if !payment.notes.isEmpty {
                                            Text(payment.notes)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }
                                Spacer()
                                Text(String(format: "$%.2f", payment.amount))
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.green)
                            }

                            // Check image thumbnail
                            if let checkImg = payment.checkImage {
                                Button {
                                    viewingCheckImage = checkImg
                                    showCheckImage = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(uiImage: checkImg)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 60, height: 36)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Check Photo")
                                                .font(.caption2)
                                                .fontWeight(.medium)
                                            Text("Tap to view")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }

                                        Spacer()

                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(8)
                                    .background(Color.gray.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }

                            // Payment attachments
                            if !payment.attachmentFileNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(payment.attachmentFileNames, id: \.self) { fileName in
                                            Button {
                                                if let img = payment.attachmentImage(for: fileName) {
                                                    viewingCheckImage = img
                                                    showCheckImage = true
                                                }
                                            } label: {
                                                if CustomerPayment.isImageFile(fileName),
                                                   let img = payment.attachmentImage(for: fileName) {
                                                    Image(uiImage: img)
                                                        .resizable()
                                                        .aspectRatio(contentMode: .fill)
                                                        .frame(width: 56, height: 56)
                                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                                } else {
                                                    VStack(spacing: 4) {
                                                        Image(systemName: "doc.fill")
                                                            .font(.title3)
                                                            .foregroundStyle(Theme.orange)
                                                        Text(String(fileName.split(separator: ".").last ?? "file"))
                                                            .font(.system(size: 8))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                    .frame(width: 56, height: 56)
                                                    .background(Color.gray.opacity(0.1))
                                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                                }
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(.top, 4)

                                HStack(spacing: 4) {
                                    Image(systemName: "paperclip")
                                        .font(.caption2)
                                    Text("\(payment.attachmentFileNames.count) attachment\(payment.attachmentFileNames.count == 1 ? "" : "s")")
                                        .font(.caption2)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { indexSet in
                        for i in indexSet {
                            customerStore.deletePayment(payments[i])
                        }
                    }

                    // Totals
                    if jobTotal > 0 {
                        HStack {
                            Text("Paid")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(String(format: "$%.2f", totalPaid))
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundStyle(.green)
                        }
                        HStack {
                            Text("Remaining")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(String(format: "$%.2f", remaining))
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundStyle(remaining > 0 ? .red : .green)
                        }
                    } else {
                        HStack {
                            Text("Total Payments")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(String(format: "$%.2f", totalPaid))
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundStyle(.green)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Payments")
                    Spacer()
                    Button {
                        showAddPayment = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            // Linked Bids
            Section {
                if linkedBids.isEmpty {
                    HStack {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.tertiary)
                        Text("No linked bids")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(linkedBids) { bid in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(bid.fenceDescription)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(bid.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "$%.2f", bid.grandTotal))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }

                Button {
                    showLinkBid = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Assign Existing Bid")
                            .foregroundStyle(Theme.orange)
                    }
                    .font(.subheadline)
                }
            } header: {
                HStack {
                    Text("Bids")
                    Spacer()
                    if !linkedBids.isEmpty {
                        Text(String(format: "Total: $%.2f", jobTotal))
                            .font(.caption)
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            // Documents
            let docs = customerStore.documents(for: customer.id)
            Section {
                if docs.isEmpty {
                    HStack {
                        Image(systemName: "doc")
                            .foregroundStyle(.tertiary)
                        Text("No documents")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(docs) { doc in
                        Button {
                            if doc.hasFile {
                                viewingDocument = doc
                                showDocumentViewer = true
                            }
                        } label: {
                            HStack(spacing: 12) {
                                if doc.isImage, let img = doc.documentImage {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                } else {
                                    Image(systemName: docIcon(for: doc.type))
                                        .foregroundStyle(Theme.orange)
                                        .font(.title3)
                                        .frame(width: 40, height: 40)
                                        .background(Theme.orange.opacity(0.1))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(doc.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 8) {
                                        Text(doc.type)
                                            .font(.caption2)
                                            .foregroundStyle(.blue)
                                        if doc.hasFile {
                                            Image(systemName: "paperclip")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(doc.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                if doc.hasFile {
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for i in indexSet {
                            customerStore.deleteDocument(docs[i])
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Documents")
                    Spacer()
                    Button {
                        showAddDocument = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            } // end admin sections
        }
        .navigationTitle(customer.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showEditSheet = true
                } label: {
                    Text("Edit")
                        .foregroundStyle(Theme.orange)
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            NavigationStack {
                EditCustomerView(customer: $customer)
            }
        }
        .sheet(isPresented: $showAddPayment) {
            NavigationStack {
                AddPaymentView(customerID: customer.id)
            }
        }
        .sheet(isPresented: $showAddDocument) {
            NavigationStack {
                AddDocumentView(customerID: customer.id)
            }
        }
        .fullScreenCover(isPresented: $showCheckImage) {
            if let img = viewingCheckImage {
                CheckImageViewer(image: img)
            }
        }
        .fullScreenCover(isPresented: $showDocumentViewer) {
            if let doc = viewingDocument {
                DocumentFileViewer(document: doc)
            }
        }
        .sheet(isPresented: $showLinkBid) {
            NavigationStack {
                LinkBidView(customer: $customer)
            }
        }
        .sheet(isPresented: $showAddGalleryPhoto) {
            NavigationStack {
                AddProjectGalleryView(
                    customerID: customer.id,
                    customerName: customer.name,
                    linkedBids: linkedBids
                ) {
                    loadGalleryPhotos()
                }
            }
        }
        .onAppear { loadGalleryPhotos() }
        .onChange(of: showAddGalleryPhoto) { _, isShowing in
            if !isShowing { loadGalleryPhotos() }
        }
        .onChange(of: showEditSheet) { _, isShowing in
            if !isShowing {
                if let updated = customerStore.customer(for: customer.id) {
                    customer = updated
                }
            }
        }
    }

    private func loadGalleryPhotos() {
        galleryPhotos = ProjectGalleryStore.shared.photos(for: customer.id)
    }

    private func docIcon(for type: String) -> String {
        switch type {
        case "Contract": return "doc.text.fill"
        case "Invoice": return "doc.plaintext.fill"
        case "Photo": return "photo.fill"
        case "Estimate": return "doc.richtext.fill"
        default: return "doc.fill"
        }
    }

    private func paymentIcon(for method: String) -> String {
        switch method {
        case "Cash": return "banknote.fill"
        case "Check": return "doc.plaintext.fill"
        case "Card": return "creditcard.fill"
        case "Zelle": return "arrow.left.arrow.right"
        case "Venmo": return "v.circle.fill"
        case "PayPal": return "p.circle.fill"
        case "Financing": return "building.columns.fill"
        default: return "dollarsign.circle.fill"
        }
    }
}

// MARK: - Check Image Viewer

struct CheckImageViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding()
            }
            .navigationTitle("Check Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

// MARK: - Add Customer View

struct AddCustomerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    @State private var name = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var source = "Manual"

    private let sources = ["Manual", "Phone Call", "Referral", "Walk-In", "Website", "Meta Messenger"]

    var body: some View {
        Form {
            Section("Contact Information") {
                TextField("Name", text: $name)
                TextField("Phone", text: $phone)
                    .keyboardType(.phonePad)
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                TextField("Address", text: $address)
            }

            Section("Source") {
                Picker("Source", selection: $source) {
                    ForEach(sources, id: \.self) { s in
                        Text(s).tag(s)
                    }
                }
            }

            Section("Notes") {
                TextEditor(text: $notes)
                    .frame(minHeight: 80)
            }
        }
        .navigationTitle("New Customer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    let profile = CustomerProfile(
                        name: name.trimmingCharacters(in: .whitespaces),
                        phone: phone, email: email, address: address,
                        notes: notes, source: source
                    )
                    customerStore.add(profile)
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: - Edit Customer View

struct EditCustomerView: View {
    @Binding var customer: CustomerProfile
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    @State private var name = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var address = ""
    @State private var notes = ""

    var body: some View {
        Form {
            Section("Contact Information") {
                TextField("Name", text: $name)
                TextField("Phone", text: $phone)
                    .keyboardType(.phonePad)
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                TextField("Address", text: $address)
            }

            Section("Notes") {
                TextEditor(text: $notes)
                    .frame(minHeight: 80)
            }
        }
        .navigationTitle("Edit Customer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    customer.name = name.trimmingCharacters(in: .whitespaces)
                    customer.phone = phone
                    customer.email = email
                    customer.address = address
                    customer.notes = notes
                    customerStore.update(customer)
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            name = customer.name
            phone = customer.phone
            email = customer.email
            address = customer.address
            notes = customer.notes
        }
    }
}

// MARK: - Add Payment View (with Check Photo + OCR)

struct AddPaymentView: View {
    let customerID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    @State private var amount = ""
    @State private var method = "Cash"
    @State private var date = Date()
    @State private var notes = ""
    @State private var checkImage: UIImage?
    @State private var showCamera = false
    @State private var showPhotoLibrary = false
    @State private var isScanning = false
    @State private var ocrResult: String?

    // Attachments
    @State private var attachments: [(image: UIImage?, fileData: Data?, fileExt: String?, label: String)] = []
    @State private var showAttachCamera = false
    @State private var showAttachPhotoLibrary = false
    @State private var showAttachFileImporter = false

    private let methods = ["Cash", "Check", "Card", "Zelle", "Venmo", "PayPal", "Financing"]

    var body: some View {
        Form {
            Section("Payment Details") {
                TextField("Amount", text: $amount)
                    .keyboardType(.decimalPad)
                Picker("Method", selection: $method) {
                    ForEach(methods, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }

            // Check photo section
            if method == "Check" {
                Section {
                    if let img = checkImage {
                        VStack(spacing: 10) {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                            if isScanning {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                    Text("Reading check amount...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if let result = ocrResult {
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text.viewfinder")
                                        .foregroundStyle(.green)
                                    Text("Detected: \(result)")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                        .fontWeight(.medium)
                                }
                            }

                            HStack(spacing: 16) {
                                Button {
                                    showCamera = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "camera.fill")
                                            .font(.caption)
                                        Text("Retake")
                                            .font(.caption)
                                    }
                                    .foregroundStyle(Theme.orange)
                                }

                                Button(role: .destructive) {
                                    checkImage = nil
                                    ocrResult = nil
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "trash.fill")
                                            .font(.caption)
                                        Text("Remove")
                                            .font(.caption)
                                    }
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            Button {
                                showCamera = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "camera.fill")
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Take Photo of Check")
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        Text("Auto-reads the check amount")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .foregroundStyle(Theme.orange)
                            }

                            Spacer()

                            Button {
                                showPhotoLibrary = true
                            } label: {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.title3)
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.viewfinder.fill")
                        Text("Check Photo")
                    }
                } footer: {
                    Text("Take a photo of the check to attach it and auto-read the amount.")
                }
            }

            // Attachments section (always visible)
            Section {
                if !attachments.isEmpty {
                    ForEach(attachments.indices, id: \.self) { index in
                        HStack(spacing: 10) {
                            if let img = attachments[index].image {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 50, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            } else {
                                Image(systemName: "doc.fill")
                                    .font(.title3)
                                    .foregroundStyle(Theme.orange)
                                    .frame(width: 50, height: 50)
                                    .background(Color.gray.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(attachments[index].label)
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                                if let ext = attachments[index].fileExt {
                                    Text(".\(ext) file")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("Photo")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Button(role: .destructive) {
                                attachments.remove(at: index)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 16) {
                    Button {
                        showAttachCamera = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                                .font(.title3)
                            Text("Camera")
                                .font(.caption2)
                        }
                        .foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity)
                    }

                    Button {
                        showAttachPhotoLibrary = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.title3)
                            Text("Photos")
                                .font(.caption2)
                        }
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity)
                    }

                    Button {
                        showAttachFileImporter = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                                .font(.title3)
                            Text("Files")
                                .font(.caption2)
                        }
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                HStack(spacing: 6) {
                    Image(systemName: "paperclip")
                    Text("Attachments")
                }
            } footer: {
                Text("Attach receipts, invoices, or photos related to this payment.")
            }

            Section("Notes") {
                TextField("Optional notes", text: $notes)
            }
        }
        .navigationTitle("Add Payment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    var checkFileName: String?
                    if let img = checkImage {
                        checkFileName = CustomerPayment.saveCheckImage(img)
                    }

                    // Save attachments
                    var savedAttachmentNames: [String] = []
                    for attachment in attachments {
                        if let img = attachment.image {
                            if let name = CustomerPayment.saveAttachmentImage(img) {
                                savedAttachmentNames.append(name)
                            }
                        } else if let data = attachment.fileData, let ext = attachment.fileExt {
                            if let name = CustomerPayment.saveAttachmentFile(data, extension: ext) {
                                savedAttachmentNames.append(name)
                            }
                        }
                    }

                    let payment = CustomerPayment(
                        customerID: customerID,
                        date: date,
                        amount: Double(amount) ?? 0,
                        method: method,
                        notes: notes,
                        checkImageFileName: checkFileName,
                        attachmentFileNames: savedAttachmentNames
                    )
                    customerStore.addPayment(payment)
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled((Double(amount) ?? 0) <= 0)
            }
        }
        .sheet(isPresented: $showCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                checkImage = image
                runOCR(on: image)
            }
        }
        .sheet(isPresented: $showPhotoLibrary) {
            CheckPhotoPicker(sourceType: .photoLibrary) { image in
                checkImage = image
                runOCR(on: image)
            }
        }
        .sheet(isPresented: $showAttachCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                attachments.append((image: image, fileData: nil, fileExt: nil, label: "Photo \(attachments.count + 1)"))
            }
        }
        .sheet(isPresented: $showAttachPhotoLibrary) {
            CheckPhotoPicker(sourceType: .photoLibrary) { image in
                attachments.append((image: image, fileData: nil, fileExt: nil, label: "Photo \(attachments.count + 1)"))
            }
        }
        .fileImporter(isPresented: $showAttachFileImporter, allowedContentTypes: [.pdf, .image, .data]) { result in
            switch result {
            case .success(let url):
                guard url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                if let data = try? Data(contentsOf: url) {
                    let ext = url.pathExtension.lowercased()
                    let fileName = url.deletingPathExtension().lastPathComponent
                    if ["jpg", "jpeg", "png", "heic"].contains(ext), let img = UIImage(data: data) {
                        attachments.append((image: img, fileData: nil, fileExt: nil, label: fileName))
                    } else {
                        attachments.append((image: nil, fileData: data, fileExt: ext, label: fileName))
                    }
                }
            case .failure:
                break
            }
        }
    }

    private func runOCR(on image: UIImage) {
        guard let cgImage = image.cgImage else { return }
        isScanning = true
        ocrResult = nil

        let request = VNRecognizeTextRequest { request, error in
            defer { DispatchQueue.main.async { isScanning = false } }
            guard let results = request.results as? [VNRecognizedTextObservation] else { return }

            var allText: [String] = []
            for obs in results {
                if let top = obs.topCandidates(1).first {
                    allText.append(top.string)
                }
            }

            // Find dollar amounts — look for patterns like $1,234.56 or 1234.56
            let combined = allText.joined(separator: " ")
            let dollarPattern = #"\$?\s?(\d{1,3}(?:,\d{3})*(?:\.\d{2})?|\d+\.\d{2})"#
            guard let regex = try? NSRegularExpression(pattern: dollarPattern) else { return }
            let matches = regex.matches(in: combined, range: NSRange(combined.startIndex..., in: combined))

            // Find the largest dollar amount (most likely the check total)
            var bestAmount: Double = 0
            var bestString = ""
            for match in matches {
                if let range = Range(match.range(at: 1), in: combined) {
                    let raw = String(combined[range]).replacingOccurrences(of: ",", with: "")
                    if let val = Double(raw), val > bestAmount && val < 1_000_000 {
                        bestAmount = val
                        bestString = String(combined[range])
                    }
                }
            }

            if bestAmount > 0 {
                DispatchQueue.main.async {
                    ocrResult = "$\(bestString)"
                    // Auto-fill amount if empty
                    if amount.isEmpty || amount == "0" {
                        amount = String(format: "%.2f", bestAmount)
                    }
                }
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }
}

// MARK: - Camera / Photo Library Picker

struct CheckPhotoPicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CheckPhotoPicker
        init(_ parent: CheckPhotoPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImagePicked(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Add Document View

struct AddDocumentView: View {
    let customerID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    @State private var name = ""
    @State private var type = "Document"
    @State private var date = Date()
    @State private var capturedImage: UIImage?
    @State private var importedFileData: Data?
    @State private var importedFileExtension: String?
    @State private var showCamera = false
    @State private var showPhotoLibrary = false
    @State private var showFileImporter = false

    private let types = ["Contract", "Invoice", "Estimate", "Photo", "Document"]

    var body: some View {
        Form {
            Section("Document Details") {
                TextField("Document Name", text: $name)
                Picker("Type", selection: $type) {
                    ForEach(types, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }

            Section {
                if let img = capturedImage {
                    VStack(spacing: 10) {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        HStack(spacing: 16) {
                            Button {
                                showCamera = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "camera.fill").font(.caption)
                                    Text("Retake").font(.caption)
                                }
                                .foregroundStyle(Theme.orange)
                            }

                            Button {
                                showPhotoLibrary = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "photo.fill").font(.caption)
                                    Text("Choose Different").font(.caption)
                                }
                                .foregroundStyle(.blue)
                            }

                            Button(role: .destructive) {
                                capturedImage = nil
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash.fill").font(.caption)
                                    Text("Remove").font(.caption)
                                }
                            }
                        }
                    }
                } else if importedFileData != nil {
                    HStack {
                        Image(systemName: "doc.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("File attached")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(".\(importedFileExtension ?? "file") • \(ByteCountFormatter.string(fromByteCount: Int64(importedFileData?.count ?? 0), countStyle: .file))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            importedFileData = nil
                            importedFileExtension = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    HStack(spacing: 16) {
                        Button {
                            showCamera = true
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "camera.fill")
                                    .font(.title2)
                                Text("Camera")
                                    .font(.caption2)
                            }
                            .foregroundStyle(Theme.orange)
                            .frame(maxWidth: .infinity)
                        }

                        Button {
                            showPhotoLibrary = true
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.title2)
                                Text("Photos")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.blue)
                            .frame(maxWidth: .infinity)
                        }

                        Button {
                            showFileImporter = true
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .font(.title2)
                                Text("Files")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.green)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 8)
                }
            } header: {
                HStack(spacing: 6) {
                    Image(systemName: "paperclip")
                    Text("Attach File")
                }
            } footer: {
                Text("Take a photo, choose from library, or import a file (PDF, etc.).")
            }
        }
        .navigationTitle("Add Document")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    saveDocument()
                }
                .fontWeight(.semibold)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .sheet(isPresented: $showCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                capturedImage = image
                importedFileData = nil
                importedFileExtension = nil
                if type == "Document" { type = "Photo" }
            }
        }
        .sheet(isPresented: $showPhotoLibrary) {
            CheckPhotoPicker(sourceType: .photoLibrary) { image in
                capturedImage = image
                importedFileData = nil
                importedFileExtension = nil
                if type == "Document" { type = "Photo" }
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image, .data]) { result in
            switch result {
            case .success(let url):
                guard url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                if let data = try? Data(contentsOf: url) {
                    let ext = url.pathExtension.lowercased()
                    // If it's an image, load as UIImage
                    if ["jpg", "jpeg", "png", "heic"].contains(ext), let img = UIImage(data: data) {
                        capturedImage = img
                        importedFileData = nil
                        importedFileExtension = nil
                        if type == "Document" { type = "Photo" }
                    } else {
                        importedFileData = data
                        importedFileExtension = ext
                        capturedImage = nil
                        if name.trimmingCharacters(in: .whitespaces).isEmpty {
                            name = url.deletingPathExtension().lastPathComponent
                        }
                    }
                }
            case .failure:
                break
            }
        }
    }

    private func saveDocument() {
        var savedFileName: String?

        if let img = capturedImage {
            savedFileName = CustomerDocument.saveDocumentImage(img)
        } else if let data = importedFileData, let ext = importedFileExtension {
            savedFileName = CustomerDocument.saveDocumentFile(data, extension: ext)
        }

        let doc = CustomerDocument(
            customerID: customerID,
            name: name.trimmingCharacters(in: .whitespaces),
            type: type,
            date: date,
            fileName: savedFileName
        )
        customerStore.addDocument(doc)
        dismiss()
    }
}

// MARK: - Document File Viewer

struct DocumentFileViewer: View {
    let document: CustomerDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if document.isImage, let img = document.documentImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding()
                } else if document.isPDF, let data = document.fileData {
                    PDFDocumentViewer(data: data)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 60))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(document.name)
                            .font(.headline)
                            .foregroundStyle(.white)
                        if let ext = document.fileName?.components(separatedBy: ".").last?.uppercased() {
                            Text(".\(ext) file")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Text("Preview not available for this file type")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
            .navigationTitle(document.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

// MARK: - PDF Viewer

struct PDFDocumentViewer: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> UIView {
        let containerView = UIView()
        containerView.backgroundColor = .black

        if let pdfDocument = CGPDFDocument(CGDataProvider(data: data as CFData)!) {
            let scrollView = UIScrollView()
            scrollView.translatesAutoresizingMaskIntoConstraints = false
            scrollView.backgroundColor = .black
            containerView.addSubview(scrollView)

            NSLayoutConstraint.activate([
                scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                scrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
                scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
            ])

            let stackView = UIStackView()
            stackView.axis = .vertical
            stackView.spacing = 8
            stackView.alignment = .center
            stackView.translatesAutoresizingMaskIntoConstraints = false
            scrollView.addSubview(stackView)

            NSLayoutConstraint.activate([
                stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
                stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
                stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8),
                stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -8),
                stackView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
            ])

            let pageCount = pdfDocument.numberOfPages
            for pageNum in 1...pageCount {
                guard let page = pdfDocument.page(at: pageNum) else { continue }
                let pageRect = page.getBoxRect(.mediaBox)
                let screenWidth = (UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.width }
                    .first ?? 390)
                let scale = screenWidth / pageRect.width
                let scaledSize = CGSize(width: pageRect.width * scale, height: pageRect.height * scale)

                UIGraphicsBeginImageContextWithOptions(scaledSize, true, 0)
                guard let ctx = UIGraphicsGetCurrentContext() else { continue }
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(CGRect(origin: .zero, size: scaledSize))
                ctx.translateBy(x: 0, y: scaledSize.height)
                ctx.scaleBy(x: scale, y: -scale)
                ctx.drawPDFPage(page)
                let pageImage = UIGraphicsGetImageFromCurrentImageContext()
                UIGraphicsEndImageContext()

                if let pageImage {
                    let imageView = UIImageView(image: pageImage)
                    imageView.contentMode = .scaleAspectFit
                    imageView.heightAnchor.constraint(equalToConstant: scaledSize.height).isActive = true
                    stackView.addArrangedSubview(imageView)
                }
            }
        }

        return containerView
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

// MARK: - Link Bid View

struct LinkBidView: View {
    @Binding var customer: CustomerProfile
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var searchText = ""

    private var availableBids: [SavedBid] {
        let linked = Set(customer.linkedBidIDs)
        let unlinked = bidsStore.bids.filter { !linked.contains($0.id) }
        if searchText.isEmpty { return unlinked }
        let query = searchText.lowercased()
        return unlinked.filter {
            $0.fenceDescription.lowercased().contains(query) ||
            $0.customerName.lowercased().contains(query) ||
            $0.customerAddress.lowercased().contains(query)
        }
    }

    var body: some View {
        List {
            if availableBids.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.title)
                            .foregroundStyle(.tertiary)
                        Text(searchText.isEmpty ? "No unlinked bids available" : "No matching bids")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else {
                ForEach(availableBids) { bid in
                    Button {
                        customerStore.linkBid(bid.id, to: customer.id)
                        if let updated = customerStore.customer(for: customer.id) {
                            customer = updated
                        }
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(bid.fenceDescription)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                HStack(spacing: 8) {
                                    if !bid.customerName.isEmpty {
                                        Text(bid.customerName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(bid.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            Text(String(format: "$%.2f", bid.grandTotal))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search bids...")
        .navigationTitle("Assign Bid")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
        }
    }
}

// MARK: - Bid Before/After Photos View

struct BidBeforeAfterPhotosView: View {
    let bid: SavedBid
    let bidsStore: BidsStore
    @State private var showBeforeCamera = false
    @State private var showAfterCamera = false
    @State private var beforePickerItems: [PhotosPickerItem] = []
    @State private var afterPickerItems: [PhotosPickerItem] = []
    @State private var beforePhotos: [UIImage] = []
    @State private var afterPhotos: [UIImage] = []
    @State private var selectedPhoto: UIImage?
    @State private var showFullPhoto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
                .padding(.vertical, 2)

            // Before Photos
            HStack(spacing: 6) {
                Image(systemName: "camera.fill")
                    .font(.caption2)
                    .foregroundStyle(Theme.orange)
                Text("Before")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Spacer()

                PhotosPicker(selection: $beforePickerItems, maxSelectionCount: 5, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }

                Button {
                    showBeforeCamera = true
                } label: {
                    Image(systemName: "camera")
                        .font(.caption)
                        .foregroundStyle(Theme.orange)
                }
            }

            if beforePhotos.isEmpty && bid.beforePhotoFileNames.isEmpty {
                Text("No before photos")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 2)
            } else {
                photoRow(photos: beforePhotos.isEmpty ? bid.loadBeforePhotos() : beforePhotos)
            }

            // After Photos
            HStack(spacing: 6) {
                Image(systemName: "camera.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
                Text("After")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Spacer()

                PhotosPicker(selection: $afterPickerItems, maxSelectionCount: 5, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }

                Button {
                    showAfterCamera = true
                } label: {
                    Image(systemName: "camera")
                        .font(.caption)
                        .foregroundStyle(Theme.orange)
                }
            }

            if afterPhotos.isEmpty && bid.afterPhotoFileNames.isEmpty {
                Text("No after photos")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 2)
            } else {
                photoRow(photos: afterPhotos.isEmpty ? bid.loadAfterPhotos() : afterPhotos)
            }
        }
        .sheet(isPresented: $showBeforeCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                addPhoto(image, type: "before")
            }
        }
        .sheet(isPresented: $showAfterCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                addPhoto(image, type: "after")
            }
        }
        .fullScreenCover(isPresented: $showFullPhoto) {
            if let photo = selectedPhoto {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: photo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
                .onTapGesture { showFullPhoto = false }
            }
        }
        .onChange(of: beforePickerItems) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { addPhoto(img, type: "before") }
                    }
                }
                await MainActor.run { beforePickerItems = [] }
            }
        }
        .onChange(of: afterPickerItems) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { addPhoto(img, type: "after") }
                    }
                }
                await MainActor.run { afterPickerItems = [] }
            }
        }
        .onAppear {
            beforePhotos = bid.loadBeforePhotos()
            afterPhotos = bid.loadAfterPhotos()
        }
    }

    @ViewBuilder
    private func photoRow(photos: [UIImage]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(photos.enumerated()), id: \.offset) { _, photo in
                    Button {
                        selectedPhoto = photo
                        showFullPhoto = true
                    } label: {
                        Image(uiImage: photo)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }

    private func addPhoto(_ image: UIImage, type: String) {
        guard let fileName = SavedBid.saveBidPhoto(image) else { return }
        var updatedBid = bid
        if type == "before" {
            updatedBid.beforePhotoFileNames.append(fileName)
            beforePhotos = updatedBid.loadBeforePhotos()
        } else {
            updatedBid.afterPhotoFileNames.append(fileName)
            afterPhotos = updatedBid.loadAfterPhotos()
        }
        bidsStore.updateBid(updatedBid)
    }
}

#Preview {
    NavigationStack {
        CustomerProfilesView()
    }
}
