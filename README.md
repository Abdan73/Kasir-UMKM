Buatkan ulang secara lengkap dan tanpa ringkasan sistem POS Kasir Sembako berbasis Google Apps Script (GAS) dan GitHub Pages yang bisa digandakan ke banyak cabang.

Struktur & kebutuhan wajib:
1. Panduan folder & spreadsheet Google Drive:
   - Folder cabang (mis. POS-CABANG-01), Spreadsheet DB_POS_CABANG_01 dengan sheet: Produk, Transaksi, StokMasuk, UtangVendor, ArusKas, Settings, Users, serta folder aset foto/logo opsional.
   - Langkah duplikasi multi-cabang (SPREADSHEET_ID, KODE_CABANG, deploy /exec, update iframe GitHub Pages, isolasi key localStorage per cabang).
2. Backend GAS (Code.gs):
   - doGet(), getPrinterHtml(), setupPosSheets(), hashPass_(), loginUser(), getBootstrapData(), saveDriveAsset_(), saveProduk(), importProdukExcel(), saveStokMasuk(), submitTransaksi(), getRiwayatTransaksi(), deleteTransaksi(), getLaporanData(), getUtangVendorData(), bayarUtangVendor(), getArusKas(), savePengeluaranKas(), savePengaturan(), getUsersList(), saveUser().
3. UI GAS (index.html):
   - 7 tab navigasi & hak akses peran (Owner, Admin, Kasir + perms): Transaksi, Barang Masuk & Produk, Riwayat, Laporan, Utang Vendor, Kas & Gaji, Struk & Akses.
   - Tema terang/redup (ikuti browser + simpan pilihan), tombol keluar tanpa blank, ikon status DB & BT di header (hijau saat terhubung, oren saat belum).
   - Sinkronisasi dua arah branding (POS_BRANDING_UPDATE -> GitHub, POS_BRANDING_SYNC -> header #hdrToko & #hdrLogo).
4. Modul Printer GAS (printer.html):
   - window.PosPrinter dengan postMessage ke GitHub bridge (POS_CHECK_BT, MUMTAZ_CHECK_BT, POS_CONNECT_BT, MUMTAZ_CONNECT_BT, MUMTAZ_PRINT_ESC, PRINT_RAWBT), ACK timeout, dan fallback RawBT / cetak browser.
5. Wrapper GitHub Pages (index.html):
   - Inline PWA manifest, ikon Bluetooth transparan tanpa latar belakang yang bisa di-drag bebas (tersimpan di localStorage), modal pairing modern (Hubungkan, Tes Cetak, Ganti Printer, Lupakan, Reset Posisi, RawBT), silent reconnect via getDevices(), dedup cetak, dan sinkronisasi judul/favicon/manifest/tema dengan GAS.

Sajikan seluruh file dalam format siap simpan/copy-paste tanpa pemotongan.
