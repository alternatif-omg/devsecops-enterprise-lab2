# Bukti Tahap 07 - Promosi ke prod

Ringkasan artefak, keputusan gerbang promosi manual, verifikasi lintas environment, promosi digest tanpa rebuild, dan rollback pada namespace `prod` di `K3S-01`.

## Ringkasan Rilis & Digest

| Rilis | Versi (`APP_VERSION`) | Commit Aplikasi | Digest Manifest OCI | Status Uji |
| --- | --- | --- | --- | --- |
| Rilis A | `0.1.0` | `e3ca187c290faa310a3137bc1b853bbbd29d40e9` | `sha256:cfacc3575bf8d7643d79eb7819ea35f77dd48233e30333c5891b4dfaf749aba8` | Baseline `staging` & `prod`, dipertahankan untuk rollback |
| Rilis B | `0.2.0` | `8233fbe80856cd6abd4bb3db3c7fc5ba44f61a9f` | `sha256:eb3b33f4392db782c8d831b9b6bc883b7a37d4e574f5ed2adb0f0ab2de332e1d` | `pytest` `5 passed`, `gitleaks` 0 temuan, `trivy` 0 `HIGH`/`CRITICAL` |

Catatan pemeriksaan Rilis B (`8233fbe`):
- Checksum tar OCI (`catalog-api-0.2.0-linux-amd64.oci.tar`): `f5d70afff178dbc4e31a599f1ff1e21cbc22e003e563f2f02bc13ecc586443ba` (terverifikasi identik lokal dan di `K3S-01`).
- Pemindaian secret & kerentanan: `gitleaks` (`20 commits scanned, no leaks found`) dan `trivy` (`Targets=2`, 0 `CRITICAL`/`HIGH`, 0 secrets).
- Kompatibilitas skema basis data: Rilis B hanya mengubah `APP_VERSION` pada header `X-App-Version` tanpa mengubah skema `products`, sehingga kompatibel mundur saat rollback ke Rilis A.

## Keputusan Gerbang Promosi Manual & Isolasi RBAC

1. **Baseline `prod` (Commit `29a4aea`)**:
   - Namespace `prod` dibangun menggunakan overlay terpisah ([deploy/overlays/prod](../../../deploy/overlays/prod)), `ServiceAccount` `prod-deployer`, kredensial DB `catalog_prod` / `api_prod`, dan sertifikat TLS `prod.lab.test`.
   - Verifikasi awal `prod.lab.test` dari `CLIENT-01`: `HTTP/2 200`, `x-app-version: 0.1.0`, `{"sku":"SKU-001","name":"Kopi Reguler"}`.
2. **Isolasi RBAC Lintas Environment**:
   - Akun `staging-deployer` ditolak (`Forbidden`) saat mencoba `get secrets` dan `patch deployment catalog` pada namespace `prod`.
3. **Verifikasi `staging` dengan Rilis B (Commit `483ee50`)**:
   - `staging.lab.test` mengembalikan `x-app-version: 0.2.0` dan `{"sku":"SKU-001","name":"Kopi Uji"}`, sementara `prod.lab.test` tetap pada `0.1.0` dan `Kopi Reguler`.
4. **Persetujuan Promosi Manual -> `prod` (Commit `a111e02`)**:
   - Disetujui promosi Rilis B ke `prod` dengan menyalin **digest persis** `sha256:eb3b33f4392db782c8d831b9b6bc883b7a37d4e574f5ed2adb0f0ab2de332e1d` ke `deploy/overlays/prod/kustomization.yaml` tanpa rebuild image.

## Promosi Rilis B ke `prod`

- `kubectl diff -k deploy/overlays/prod` sebelum penerapan hanya menampilkan perubahan image Deployment `prod/catalog` (tanpa menyertakan objek `Secret`).
- Baik `staging` (`catalog-799f6b5b5c-2jz8j`) maupun `prod` (`catalog-799f6b5b5c-5hpln`) menjalankan `imageID` yang sama (`sha256:eb3b33f4392db782c8d831b9b6bc883b7a37d4e574f5ed2adb0f0ab2de332e1d`), namun membaca database masing-masing (`Kopi Uji` vs `Kopi Reguler`).

![Promosi Rilis B ke prod dengan digest identik dan data berbeda](promosi.png)

## Rollback `prod` ke Rilis A

- Melalui commit Git `b48bc38`, digest pada [deploy/overlays/prod/kustomization.yaml](../../../deploy/overlays/prod/kustomization.yaml) dikembalikan ke Rilis A (`sha256:cfacc3575bf8d7643d79eb7819ea35f77dd48233e30333c5891b4dfaf749aba8`), tanpa membangun ulang image karena Rilis A tetap dipertahankan di `containerd` `K3S-01`.
- Setelah rollout (`catalog-7b7ffdcf58-ljjrq`), `prod.lab.test` kembali melayani `x-app-version: 0.1.0` dengan data `{"sku":"SKU-001","name":"Kopi Reguler"}`, sementara `staging.lab.test` tetap melayani Rilis B (`x-app-version: 0.2.0`, `Kopi Uji`).

![Rollback prod ke Rilis A melalui perubahan digest di Git](rollback.png)

Log ringkas lengkap tersedia di [verifikasi.txt](verifikasi.txt).
