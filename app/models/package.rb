# == Schema Information
#
# Table name: packages
#
#  id          :bigint           not null, primary key
#  created     :datetime
#  description :string
#  github_url  :string
#  name        :string
#  registered  :boolean
#  search      :text
#  slug        :string
#  stars       :integer
#  updated     :datetime
#  website     :string
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_packages_on_slug     (slug) UNIQUE
#  index_packages_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class Package < ApplicationRecord
  JULIA_RUNTIME_UUID = "1222c4b2-2114-5bfd-aeef-88e4692bbb3e"
  JULIA_INSTALL_URL = "https://julialang.org/downloads/"

  def julia_runtime?
    uuid == JULIA_RUNTIME_UUID
  end
  # Retired rows retain their historical slug and source metadata.
  default_scope { where(canonical_package_id: nil, fixture_excluded: false) }

  belongs_to :canonical_package, class_name: "Package", optional: true

  belongs_to :user, counter_cache: true

  extend FriendlyId
  # Package member routes expose show. The workspace has a dedicated route.
  friendly_id :slug do |config|
    config.reserved_words = []
  end

  # Reviewed package URLs from the pre-retirement catalog.
  RETIRED_SLUGS = {
    "adfixtures" => "f4c5db17-3a4c-4f8b-b1de-e1f76a5b8e84",
    "adfixtures-114781d2" => "114781d2-3049-4c58-b3ab-bb4a1376abee",
    "adfixtures-38d65565" => "38d65565-7409-4a25-8dde-f48d00d9209f",
    "adfixtures-41449461" => "41449461-b2c2-488a-a321-893cd7010c89",
    "adfixtures-87deffd3" => "87deffd3-0d35-4a6b-a94a-2bf7fee064e7",
    "adfixtures-88035cd3" => "88035cd3-dce1-471d-b78e-eb10797b6387",
    "adfixtures-a039981f" => "a039981f-f823-4177-b744-be8de6cdc156",
    "adfixtures-a4d4e52d" => "a4d4e52d-27b0-4ae9-bfb9-48ccee6e83bd",
    "adfixtures-ec1ee8ad" => "ec1ee8ad-3b9d-4294-a190-df7eed043993",
    "adfixtures-f886e973" => "f886e973-ddfd-4000-952a-93f7b8fb1b55",
    "allplugins" => "c51a4d33-e9a4-4efb-a257-e0de888ecc28",
    "appproject" => "e15c76da-89c0-4887-b28e-6f026571847c",
    "apptestpkg" => "7b8d5a21-0f43-4c11-9c2e-000000000042",
    "artifactselectordependency" => "b8df255f-45df-4e3b-8d04-6a7f7496dbd4",
    "artifactselectorwithdependency" => "7c6079c5-a915-4b4f-9520-edc242524eb1",
    "asyncfinalizerstests" => "ae016fc0-df51-49ef-8961-817465c70c6b",
    "b" => "7d3a1c52-5b8e-4f0a-9c61-2e4b8f1d6a02",
    "bar-ab000000" => "ab000000-0000-0000-0000-000000000002",
    "basedirs_testbadassign" => "994b7027-e696-44ef-83f8-780abb4563ff",
    "basedirs_testjuliac" => "51044e4b-aae8-44a4-aff2-cd76144ddcb7",
    "basedirs_testpromiseassign" => "f4a540fd-5d51-4f4c-9df2-89402e76b06c",
    "basic-1a2b3c4d" => "1a2b3c4d-0000-4000-8000-000000000001",
    "basicpkg" => "3a1e1c62-9a5f-4a7f-8e0a-9b2c1d5e7f01",
    "basicpkg-b19a1c2f" => "b19a1c2f-3d4e-4a5b-8c6d-7e8f9a0b1c2d",
    "benchmarkconfigsweepstests" => "16b1812c-0fc2-4241-a58b-cd8b08f763a6",
    "benchperfconfigsweepstests" => "9adaed9a-5e85-4496-abec-2a8a76483f3a",
    "benchperftests" => "dbd6d7b4-c1be-4615-9593-44fde9a99c40",
    "bootcamp" => "98c81609-3304-41f6-b6a4-a9a447268426",
    "c-4ee78ca3" => "4ee78ca3-4e78-462f-a078-747ed543fa85",
    "chromo" => "c7dd2e2e-c9e0-463d-b06a-307d4ad59388",
    "colorpackage" => "a1b2c3d4-0001-0002-0003-000000000008",
    "concurrentcollectionstests" => "b7fbf168-c556-43a0-bc7b-f61cbc17117d",
    "concurrentutilstests" => "71323e17-78a0-422b-bf72-5bc6433f3048",
    "conformance" => "8f0b6e7c-2a41-4d3b-b5e9-7c1d0a6f4e22",
    "contextmanagerstests" => "89da2dd1-b8ac-4288-9790-72044e7c261b",
    "continuoustimesemtestcache" => "ee500ddf-c2d6-485a-8e4b-fa975ad33c0a",
    "convertbindings" => "b9fd2403-60cc-4f4d-b465-724966541a04",
    "counterbindings" => "3292aef8-ef02-43fa-a7c8-8b985cdffd5b",
    "cputargetdep" => "6c0f1e50-f17c-460a-8e84-8cb2c32eafcc",
    "customtestset" => "19d8228f-71fc-4fca-a505-eca906948e95",
    "day01-e98bf66b" => "e98bf66b-9717-42b0-9fc5-e7945bd2d42f",
    "defaultsapp" => "4cf74bde-7528-458f-ac65-cfcafbde3308",
    "defaultshandlers" => "4ce6d3d1-4c2f-4029-ae1b-9b1a3ef2983c",
    "defaultshost" => "6cac0fce-5921-4254-9b36-303909735a84",
    "demo-e92d82a4" => "e92d82a4-9180-4642-a63d-d5464dca6941",
    "differentcompatworkspace" => "77777777-7777-7777-7777-777777777777",
    "diffusion3d_amdgpu" => "a4dced44-8a7a-478b-bd8d-24d2cfa57376",
    "diffusion3d_polyester" => "21dd7ca1-9249-4d3e-b366-1b777d29ed82",
    "diffusion3d_threads" => "763c5dee-143d-409d-8529-7cbbae6ea527",
    "doc-ff35efbe" => "ff35efbe-6abb-426a-8b85-b644a1a15761",
    "documentationoverviewtests" => "55f181ea-0cf7-4857-a33b-81fe70267f9c",
    "dontpass" => "550ce164-60c1-53a9-8c5b-16f535851c87",
    "dummypackage" => "d56c877c-c572-4b7f-9f2e-7d24fd6b5b05",
    "equalitycompatpackage" => "99999999-9999-9999-9999-999999999999",
    "externaldocstringstests" => "1570c503-9603-4b85-9715-da1e886a80c4",
    "fakeci" => "1a2b3c4d-0000-4000-8000-000000000010",
    "fakepackage" => "e7710330-f5bf-4dfb-9db8-d5891941acbf",
    "fakepackage1" => "9c6a4105-e713-43d4-8113-9b9a5020bb71",
    "fakepackage2" => "7d4b04ae-8520-4e92-a646-6dc642468aac",
    "fakepackage3" => "64ea69ba-22bc-4917-97b4-c93519e8787c",
    "faulty" => "1a2b3c4d-0000-4000-8000-000000000002",
    "fixturepkg" => "ab9d5715-5e5b-44e1-9dac-b53f957de7e2",
    "foldschainrulestests" => "dca4b7c6-7df9-4a53-90df-efd94d53b4e7",
    "foldscudatests" => "d11caea5-3c98-4cd5-8a56-9589fe6662ee",
    "foldspreviewtests" => "289937aa-a121-4eb3-89fd-857dabee71e0",
    "fromfiletestpack" => "71320c77-e188-469a-8a6e-ddfae32094c5",
    "generateddemo" => "9138ff2b-a869-4fe2-9ac4-af6de9d79200",
    "gitlabjuliademo" => "e39a1088-0b52-11e9-0e07-0737281375f9",
    "glob-5b1c6f1e" => "5b1c6f1e-7c3a-4e57-9a52-0f6d4e7a3b07",
    "greeter" => "6a4b8f1e-2d93-4c7a-b0e5-91d3c7f5a826",
    "greeting" => "0d5a1c55-3f7b-4a6e-9a51-6c1f4f9e2b10",
    "hangingpackage" => "a1b2c3d4-0001-0002-0003-000000000005",
    "hangpkg" => "7c4d2b1e-5f8a-4e3b-9a6c-2d1e8f7b3a45",
    "hellobindings" => "35c22c9e-e49c-4fcf-8c0a-7ff7e6d96b31",
    "hellopurifier" => "5b0e3c4e-7c1e-4f0c-9e5a-2f3a6b1d8c41",
    "historictests" => "6514567b-2c5b-4ad7-84b6-99f3aadd4f5a",
    "images-0084eb82" => "0084eb82-b3cd-46ad-99fe-fd2b924b919f",
    "inferopttestutils" => "da316ebf-0808-4679-97b0-38aabd8f7bf9",
    "invalida" => "be40ca7b-3ee8-492f-a3f1-50c058e54caf",
    "invalidb" => "a42b4e8e-6a4b-44b6-b248-98d749f72523",
    "invalidc" => "ac24b6e5-9ce8-4da6-b046-32dfc5c72d9b",
    "invalidd" => "4e53dc45-bfb2-4a6a-a95b-d850d77a7d07",
    "invalide" => "f916d1c3-0cdb-4773-9621-29945992b959",
    "issue67" => "733e8c71-a500-4b08-a77e-fd5a6a04edc3",
    "jllpackage" => "88888888-8888-8888-8888-888888888888",
    "jnvkernelonly" => "6f1c3b0e-8c1d-4c2a-9a55-2d6b0e7a4f13",
    "jottest1" => "bcff64d5-0a12-4a31-acf1-7f1783a164c6",
    "jottest2" => "cb606d4f-d953-4654-8ee2-f423335c1d07",
    "juliamoduletest" => "61727b1b-1923-47f0-bc7b-0f086361f7f4",
    "juliaprojectformattertests" => "46fc3162-3df7-478a-8758-796bb2c7b1b4",
    "juliotests" => "0aa1c9e4-4aed-40bd-8113-938f83d0ae35",
    "leftrighttests" => "832fe779-4fad-4b66-9a3d-2a375a6b8281",
    "librarypackage" => "12345678-1234-5678-1234-567812345679",
    "lintpkg" => "5c8b2a41-7d3e-4b6a-9f12-3e4d5a6b7c02",
    "localpkg-fcf55292" => "fcf55292-0d03-4e8a-9e0b-701580031fc3",
    "localutils" => "5c1f8d2a-3b7e-4f0a-9c61-2d84e0b7a913",
    "locationpackage" => "a1b2c3d4-0001-0002-0003-000000000007",
    "lockstests" => "c5ebefd3-8e39-476f-959e-963cef48f80f",
    "loglevelpkg" => "9d4f1c07-2a6b-4e35-8f10-000000000077",
    "magictests" => "86b2ee99-db01-4838-bcee-86a7c5c1c23f",
    "memoryaccessestests" => "a9ac46e4-ce2f-4ad3-8de6-60d61f935837",
    "memorypackage" => "a1b2c3d4-0001-0002-0003-000000000006",
    "mimefileextensionstests" => "d803c80a-76ae-4fd1-8a98-78562abd182a",
    "minibude" => "2f7434cc-9e25-426a-818f-4b8ba496e7fb",
    "miplearnt" => "92db8938-9c6a-4af6-8bcc-af424cd0e2d5",
    "moda" => "a32e2e01-01a9-418d-9b94-b3b59314d0cc",
    "modb" => "1f443fa9-d801-49d7-85a0-b381b1f56192",
    "modc" => "df9190fa-7efd-4656-b7a4-f08ddd3526a5",
    "mossquantumdemobackend" => "f77d1565-7c82-45b1-9c81-5c55c170c2ea",
    "mossquantumdemogates" => "37c753f1-5e35-4d6d-9b2b-344d3495cb33",
    "myapp" => "4076af6c-e467-56ae-b986-b466b2749574",
    "myapp-db720973" => "db720973-4501-4752-a6cf-243dbe42b2b4",
    "myifeproject" => "6bd80645-0264-59fc-8d3b-8039681d527f",
    "nodeps" => "2520ce14-60c1-53a9-8c5b-16f535851c44",
    "oldtestreportsindeps" => "19d8228f-71fc-4fca-a505-eca906948e9b",
    "orihimetests" => "0d3ec76d-bbba-4425-a4fe-4e2b94030c8b",
    "parallelidmappingstests" => "43b734e9-27c8-44ff-89de-761cb6b68464",
    "parallelismhintstests" => "5ebc813a-7c03-4281-95bc-f49dfcbebc5a",
    "parametricinversiontestutils" => "c9df7d97-9b3b-4ef1-a62f-8dc2fdc1a53b",
    "pars" => "76967ceb-6cca-4f43-becf-c25fd4941580",
    "pkg1-0d733eb5" => "0d733eb5-97ac-4a4a-9738-0f33664ba196",
    "pkg2" => "df0ae394-da6f-45d5-857b-fe46f2dd6ae6",
    "pkg3" => "8e8c87e8-d389-41a9-b801-d72778e29757",
    "pkgc" => "c8e0c308-2b2c-4e17-bb0b-031502754b83",
    "pkgd" => "3a5fa9f4-f0a4-4856-859e-2bf0c30232a7",
    "pkge" => "06e9d836-39c2-490c-9c31-7a346e629b57",
    "pkgf" => "b2b4d567-0c8b-42d7-ac82-20f7ad6e670c",
    "pkgtest1" => "75041775-571a-4e75-8a15-6eeecd70cfb9",
    "pkgtest2" => "26174172-8916-43b6-ab8f-c89589f490e3",
    "pkgtest3" => "daf9d384-9d40-4df0-97e5-2d9f5c5e46fb",
    "precompile2" => "b5c165e8-4546-4a1a-b4d9-14b364552181",
    "precompiletest" => "e6c8e1e0-1a2b-4c3d-9e5f-6a7b8c9d0e1f",
    "preludedictstests" => "0c956f18-cfd4-43a4-9cf0-5e3ab6807e97",
    "reagentstests" => "898c1cac-031f-4e89-a542-23d13fb5dfe5",
    "recyclerstests" => "58427fc8-500b-4c12-a1c9-29e8507b25cf",
    "relappproject" => "706ac13b-b18e-4f00-9ffc-1dbfdac0cb20",
    "relogt" => "d5238ab2-e29b-4856-ba0f-d2b80f40b47d",
    "routesapp" => "7730445b-5107-456b-8a06-87afb93eab9e",
    "run-f4b56f4d" => "f4b56f4d-1903-47e9-bd5a-ecb8d5c6e142",
    "runtimefixture" => "af8fd2c9-973c-4c8b-b1db-3d64b6d2987a",
    "samplemockedtests" => "9c5793d0-c1ca-4a19-9188-deee6ccc60f0",
    "samplemultiplepackage1" => "d38b7c11-9bf5-4594-91af-f0bff3bcde4c",
    "samplemultiplepackage2" => "68dff80f-e50b-41d4-ad3c-54d433a60e6f",
    "samplesimplepass" => "77bf0cf7-c919-404c-862c-9772cfe75c05",
    "schedulerstests" => "f0e49c10-f119-4175-b044-89dfaffbd5e9",
    "selfdevtestmanifest" => "1cda0850-20f2-4a85-a119-95c26fe5cbc8",
    "selftestpkg" => "46b07633-27a9-4e36-b0c5-b8d299604425",
    "shop-5a3c7e61" => "5a3c7e61-1b2f-4c8e-9d61-0f5e2b7c4a11",
    "showgraphviztests" => "8fae9341-98ff-4d90-97f0-805ed17700d6",
    "sims" => "4e7970e2-b009-4747-a1d4-46ec310c6c67",
    "skippkg" => "5c1b9e42-3f8a-4d77-9a21-6b0e4c8f1d33",
    "slope-93c09503" => "93c09503-6421-44a9-a6eb-23231edc7ba1",
    "stalec" => "f6b5ece7-60fa-49fc-ba7e-b783050e37f1",
    "standalone" => "1a2b3c4d-0000-4000-8000-000000000005",
    "staticstoragestests" => "7a10d888-f896-4a40-96b5-15e81063b5de",
    "stopwatchestests" => "77cc460b-29e5-458f-bd5e-ba4a9db4c8e3",
    "strictnegative" => "9fb20513-a6ae-48a4-b0de-04280096f1f5",
    "strictpositive" => "b799c4c9-85ca-4197-a5c7-f5b56df68181",
    "subpackagea" => "55555555-5555-5555-5555-555555555555",
    "subpackageb" => "66666666-6666-6666-6666-666666666666",
    "syncbarrierstests" => "7eeaeb1c-33e6-4196-80b0-eeb5933ce8e9",
    "tandemrngpurerngsconformance" => "e5e8d4d5-1497-4f10-8297-32343aaf7de8",
    "tandemrngpurerngscpuconformance" => "0f74e21b-79d2-4795-aa9c-60b7a7457148",
    "tandemrngreactantconformance" => "e8916ae2-b027-445e-bc19-d194d916e2c7",
    "tapirbenchmarks2tests" => "3e7720be-5f94-4c50-abb8-90376fb81528",
    "tapirschedulerstests" => "e1d0b974-9045-4267-96ef-7df8a1129a11",
    "taskdaganalyzerstests" => "a1e3c549-56d2-453a-8203-9849ee68728f",
    "terminatorstests" => "baadddeb-8572-40dc-aab6-c94c27e0cc9a",
    "test" => "18a1604b-bf8b-4013-a677-65860b13cafc",
    "test-7afedf44" => "7afedf44-bc39-4166-a2ea-30705e49fb70",
    "test-b57be33d" => "b57be33d-b7d6-4d6f-872f-82ea046ceb0b",
    "testdirectextension" => "f446dfe5-66ce-4684-9abf-53561df9f9a0",
    "testendexpr" => "4560ce14-60c1-53a9-8c5b-16f535851c77",
    "testfunctionrunnertests" => "963707da-884f-4883-884e-c5fbb4a60bda",
    "testpackage-2474edba" => "2474edba-f46f-47d4-968b-3ddd452486df",
    "testpackage-3de84ad7" => "3de84ad7-74ec-4978-af9b-7fbc7fd80352",
    "testpackage-5558094e" => "5558094e-8230-4a5f-be5d-17f6d252e568",
    "testpackage-ccdc5d33" => "ccdc5d33-6a99-482d-ae46-fe24bd621026",
    "testpackage1" => "9065cccb-c020-4d69-8e72-36b399042d86",
    "testpackage2-e96a28cf" => "e96a28cf-4dd7-4c6b-9ef5-ef7977717e23",
    "testparseerror" => "2ef9bb80-a223-4d9a-b8c4-554ae5050560",
    "testpkg" => "a1172fb3-f03b-46d1-aab3-7b5cb3128a7b",
    "testpkg-0b677583" => "0b677583-7719-5417-97d5-0bb959d9de70",
    "testpkg-87ba5f82" => "87ba5f82-8271-4dfc-8d8f-dcd99beeaf9d",
    "testpkg-9d101d48" => "9d101d48-6957-4f1f-b48a-494f3e7aeffb",
    "testpkg-ca9a62f7" => "ca9a62f7-276b-467a-b2c2-a144e0b54646",
    "testprecompile" => "9b46bfa1-7e7a-4e73-b8d6-7c4c57d090ce",
    "testprecompile2" => "7fd9c7c1-bae8-496a-aa66-4a9878cd045a",
    "testprojectfile" => "7770ce14-60c1-53a9-8c5b-16f535851c88",
    "testproviderpkg" => "0abfdf01-ee0b-4279-9694-f097aec3ad32",
    "testsinsrc" => "3520ce14-60c1-53a9-8c5b-16f535851c45",
    "testswithdeps" => "3ef0d59a-7f5b-48e9-8833-7baa3598d41d",
    "testusingnames" => "ad5af708-d1e5-4d28-9e91-6798178ddbab",
    "threadedscanstests" => "7ec95962-34a4-42ed-99a6-872b255397a0",
    "tinygeometry" => "b882dd89-6096-44b0-8cba-e0fcc828fead",
    "toystencilstests" => "86c2100d-3765-405c-965a-5563b8fee3a5",
    "trytests" => "18ac1dc4-3454-4077-bdbe-c46d281bdc32",
    "undefinedpositive" => "ae00e74d-c9d1-4c5b-96ae-a89e2373d18f",
    "unionarrayscudatests" => "8106f4ae-0388-4bd1-9e3f-399fe7ea23bc",
    "unionarraystests" => "a66ddc63-82b4-4fd3-8fb7-6a8ed6db2f9a",
    "unitcommitmentt" => "a3b7a17a-ab64-45e4-a924-cd5ae7dc644e",
    "usescompiletimepreferences" => "ae19552e-0746-a912-f9bf-d305dc8664c6",
    "utils-8f1e0d2c" => "8f1e0d2c-3b4a-4c5d-8e6f-7a8b9c0d1e2f",
    "versioned2" => "3a4c0187-8e98-47c1-abc0-783d1a175621",
    "versionedmanifestpackage" => "33333333-3333-3333-3333-333333333333",
    "virtualexecutionfixture" => "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
  }.freeze

  SLUG_LOCK_ID = 301377
  SLUG_HISTORY_SCOPE = "package_permalink"
  attr_accessor :defer_slug_assignment
  around_create :assign_initial_slug, unless: -> { defer_slug_assignment || slug.present? }

  def self.lock_slugs
    connection.execute("SELECT pg_advisory_xact_lock(#{SLUG_LOCK_ID})")
  end

  def self.slug_history
    FriendlyId::Slug.where(sluggable_type: name, scope: SLUG_HISTORY_SCOPE)
  end

  def self.reserved_package_slug?(slug, uuid = nil)
    slug == "xmlstructtools" || retired_namesake?(slug, uuid)
  end

  def self.retired_namesake?(slug, uuid)
    RETIRED_SLUGS.key?(slug) && RETIRED_SLUGS[slug] != uuid
  end

  def self.suffixed_slug(base, uuid, id)
    hex = uuid ? uuid.delete("-") : Digest::SHA256.hexdigest(id.to_s)
    (8..hex.size).each do |length|
      candidate = "#{base}-#{hex[0, length]}"
      return candidate unless yield(candidate)
    end
    raise "No available slug for package #{id}"
  end

  def assign_initial_slug
    self.class.lock_slugs
    yield
    base = name.to_s.parameterize.presence || "package"
    taken = ->(candidate) do
      Package.reserved_package_slug?(candidate, uuid) || Package.unscoped.exists?(slug: candidate) ||
        Package.slug_history.exists?(slug: candidate) ||
        (candidate.match?(/\A\d+\z/) && Package.where.not(id: id).exists?(id: candidate))
    end
    assigned = taken.call(base) ? Package.suffixed_slug(base, uuid, id, &taken) : base
    update_columns(slug: assigned)
  end
  private :assign_initial_slug

  class SlugAssignment
    Row = Struct.new(:id, :name, :slug, :uuid, :canonical_id, :excluded, :registered, :stars, :created, :registration, :requests) do
      def base
        name.to_s.parameterize
      end

      def active?
        canonical_id.nil? && !excluded
      end

      def rank
        [registration, -requests.to_i, -stars.to_i, created ? created.to_r : Float::INFINITY, uuid || "~", id]
      end
    end

    REGISTRATION = <<~SQL.squish.freeze
      CASE WHEN catalog_metadata @> '#{PackageSearch::GENERAL}'::jsonb
             OR catalog_metadata @> '{"registrations":[{"registry":{"name":"General"}}]}'::jsonb THEN 0
           WHEN registered THEN 1 ELSE 2 END
    SQL

    attr_reader :moves, :registered_cases, :registered_resolved

    def initialize
      rows = Package.unscoped.pluck(:id, :name, :slug, :uuid, :canonical_package_id, :fixture_excluded, :registered, :stars, :created)
        .map { |values| Row.new(*values) }
      current = rows.filter_map { |row| [row.slug, row] if row.slug.present? }.to_h
      history = Package.slug_history.pluck(:slug, :sluggable_id).to_h
      by_id = rows.index_by(&:id)
      historical_owners = history.transform_values { |id| by_id[id]&.canonical_id || id }
      @history = history
      active = rows.select(&:active?)
      numeric = active.index_by { |row| row.id.to_s }
      groups = active.group_by(&:base)
      groups.delete("")
      groups.reject! do |base, group|
        group.one? && group.first.slug == base && !Package.retired_namesake?(base, group.first.uuid)
      end
      ranked = groups.values.flatten.index_by(&:id)
      Package.unscoped.where(id: ranked.keys).pluck(:id, Arel.sql(REGISTRATION), Arel.sql(DiscoverySignals::REQUEST_COUNT))
        .each do |id, registration, requests|
          ranked.fetch(id).registration = registration
          ranked.fetch(id).requests = requests
        end
      @moves = []
      @registered_cases = @registered_resolved = 0
      assigned = {}
      losers = []

      groups.sort.each do |base, group|
        winner = group.min_by(&:rank)
        incumbent = current[base]
        incumbent = nil if incumbent && Package.retired_namesake?(base, incumbent.uuid)
        historical_owner = historical_owners[base]
        reserved = Package.reserved_package_slug?(base, winner.uuid)
        promote_alias = !reserved && incumbent&.canonical_id == winner.id &&
          (!historical_owner || historical_owner == winner.id)
        # A reviewed alias, an unrelated historical URL, or a numeric URL can already own this path.
        eligible = if incumbent
          incumbent.id == winner.id || promote_alias ||
            (!reserved && !historical_owner && incumbent.active? && incumbent.name.to_s.casecmp?(winner.name))
        else
          !reserved && [historical_owner, numeric[base]&.id].compact.all? { |id| id == winner.id }
        end
        registered_cases = if !incumbent&.active? || !incumbent.registered
          group.count { |row| row.registration < 2 && row.slug.present? && row.slug != base }
        else
          0
        end
        @registered_cases += registered_cases

        plain_owner = eligible ? winner : group.find { |row| row == incumbent }
        if eligible
          assigned[base] = winner.id
          record_move(winner, base)
          record_move(incumbent, nil) if promote_alias
          @registered_resolved += registered_cases if winner.registration < 2
        end
        losers.concat(group.reject { |row| row == plain_owner })
      end

      losers.sort_by(&:rank).each do |row|
        destination = Package.suffixed_slug(row.base, row.uuid, row.id) do |candidate|
          Package.reserved_package_slug?(candidate, row.uuid) ||
            [current[candidate]&.id, historical_owners[candidate], assigned[candidate]].compact.any? { |id| id != row.id }
        end
        assigned[destination] = row.id
        record_move(row, destination)
      end
      @moves.sort_by! { |row, _| row.id }
    end

    def apply
      return if moves.empty?

      destinations = moves.filter_map(&:last).to_set
      history = moves.filter_map do |row, _|
        next if row.slug.blank? || @history.key?(row.slug) || Package.retired_namesake?(row.slug, row.uuid)
        # A promoted alias keeps its reviewed owner if that package later changes slugs.
        next if destinations.include?(row.slug) && row.canonical_id.nil?

        { slug: row.slug, sluggable_id: row.id }
      end
      Package.slug_history.insert_all!(history) if history.any?
      Package.unscoped.where(id: moves.map { |row, _| row.id }).update_all(slug: nil)
      connection = Package.connection
      values = moves.filter_map do |row, destination|
        "(#{row.id}, #{connection.quote(destination)})" if destination
      end
      connection.execute(<<~SQL) if values.any?
        UPDATE packages SET slug = assignments.slug
        FROM (VALUES #{values.join(", ")}) AS assignments(id, slug)
        WHERE packages.id = assignments.id
      SQL
    end

    private

    def record_move(row, destination)
      @moves << [row, destination] if row.slug != destination
    end
  end

  def self.reassign_slugs(dry_run: false)
    transaction do
      lock_slugs
      assignment = SlugAssignment.new
      assignment.apply unless dry_run
      assignment
    end
  end

  include PgSearch::Model

  pg_search_scope :shallow_search,
    order_within_rank: "packages.updated DESC",
    against: { name: 'A', description: 'B' },
    using: { tsearch: { prefix: true } }

  has_one :readme, dependent: :destroy

  has_many :labels, dependent: :destroy
  has_many :categories, through: :labels

  has_many :depender_dependencies, class_name: "Dependency", foreign_key: "depender_id", dependent: :destroy
  has_many :dependee_dependencies, class_name: "Dependency", foreign_key: "dependee_id", dependent: :destroy

  has_many :depending, through: :depender_dependencies, source: :dependee
  has_many :dependents, through: :dependee_dependencies, source: :depender

  has_many :suggestions

  after_save :sync_current_evidence_releases, if: -> { saved_change_to_catalog_metadata? || saved_change_to_uuid? }

  def sync_current_evidence_releases
    previous_metadata = saved_change_to_catalog_metadata&.first || catalog_metadata
    previous_uuid = saved_change_to_uuid? ? uuid_before_last_save : uuid
    previous = CurrentEvidenceRelease.coordinates(previous_uuid, previous_metadata)
    current = CurrentEvidenceRelease.coordinates(uuid, catalog_metadata)
    return if previous == current

    CurrentEvidenceRelease.where(package_id: id).delete_all
    CurrentEvidenceRelease.insert_all!(current.map { |row| row.merge(package_id: id) }) if current.any?
  end
  private :sync_current_evidence_releases

  def self.aliases
    unscoped.where.not(canonical_package_id: nil)
  end

  def self.permalink_record(value)
    slug = value.downcase
    [slug, slug.delete_suffix(".jl")].uniq.each do |candidate|
      current = unscoped.find_by(slug: candidate)
      return current if current

      historical_id = slug_history.where(slug: candidate).pick(:sluggable_id)
      next unless historical_id

      target = unscoped.find_by(id: historical_id)
      return unless target

      return new(slug: candidate, canonical_package: target.canonical_package || target,
                 catalog_metadata: target.catalog_metadata.slice("fixture_exclusion"))
    end

    # A fresh import has no slug history for a namesake promoted to the plain URL.
    match = /\A(.+)-([0-9a-f]{8,32})\z/.match(slug.delete_suffix(".jl"))
    return unless match

    base, prefix = match.captures
    matches = unscoped.where(uuid: prefix.ljust(32, "0")..prefix.ljust(32, "f")).limit(2).to_a
    target = matches.first if matches.one?
    return unless target && target.slug == base && target.name.to_s.parameterize == base &&
      !target.fixture_excluded? && !target.canonical_package_id

    new(slug: slug, canonical_package: target)
  end

  def self.find_permalink(value)
    record = permalink_record(value)
    return if record&.catalog_metadata&.key?("fixture_exclusion")

    record&.canonical_package || record
  end

  def excluded_project_status
    exclusions = catalog_metadata["fixture_exclusion"]
    return if exclusions.blank?

    case exclusions.map { |record| record["disposition"] }.uniq
    when ["repository_benchmark_environment"] then "historical_application_environment"
    when ["repository_generated_sample"] then "historical_generated_sample"
    when ["repository_ci_tutorial"] then "historical_tutorial"
    when ["repository_exercise_solution"] then "historical_exercise_solution"
    when ["repository_placeholder_module"] then "historical_placeholder"
    when ["repository_documentation_environment"] then "historical_documentation_environment"
    when ["repository_reproduction_environment"] then "historical_reproduction_environment"
    when ["repository_example_scaffold"] then "historical_example_scaffold"
    else "historical_fixture"
    end
  end

  def self.find_permalink!(value)
    find_permalink(value) || friendly.find(value.downcase.delete_suffix(".jl"))
  end

  def repository_activity
    sources = activity_sources
    self.class.repository_activity_at(*sources) if sources
  end

  def activity_sources
    return if stdlib || unresolved_source? || publisher_identity_differs?

    source = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    alternate = activity_repository(catalog_metadata.dig("forge", "url"))
    [source, alternate].compact.uniq.select { |url| source&.casecmp?(url) }.presence
  end

  def historical_repository_activity
    return [] if stdlib

    current = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    registrations = catalog_metadata.values_at("registrations", "historical_registrations").compact.flatten
    registrations.filter_map do |registration|
      source = activity_repository(registration["repository"])
      next if !source || source.casecmp?(current.to_s)

      self.class.repository_activity_at(source)&.merge("registry" => registration.fetch("registry"))
    end.uniq
  end

  def verified_history_release?(record)
    registry, version, tree = record.values_at("registry", "version", "tree")
    return false unless record["uuid"] == uuid && tree.to_s.match?(/\A[a-f0-9]{40}\z/) &&
      !release_identity_conflict(registry, version, tree)

    catalog_metadata.values_at("registrations", "historical_registrations").compact.flatten.any? do |entry|
      entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
    end
  end

  def reviewed_author_declaration?(record)
    return false unless verified_history_release?(record)

    fields = Array(catalog_metadata["release_fields"]).select do |entry|
      entry.values_at("registry", "version", "tree") == record.values_at("registry", "version", "tree")
    end
    fields.empty? || fields.any? do |entry|
      entry.dig("project", "blob") == record["blob"] && entry.dig("project", "path") == record["path"]
    end
  end

  def publisher_timeline(namespace, reviewed_moves: [])
    current = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    moves = Array(catalog_metadata["source_history"]).select do |event|
      event["kind"] == "publisher_repository_move" &&
        (!event["uuid"] || event["uuid"] == uuid) && event.dig("destination_project", "uuid") == uuid &&
        activity_repository(event["repository"])&.casecmp?(current.to_s) &&
        event["declaration_blob"].to_s.match?(/\A[a-f0-9]{40}\z/) &&
        activity_repository(event["previous_repository"]) &&
        URI.parse(event["source"].to_s).is_a?(URI::HTTPS)
    rescue URI::InvalidURIError
      false
    end
    moves.concat(reviewed_moves.select do |move|
      verified_history_release?(move) && move.values_at("previous_repository", "repository").any? do |repository|
        namespace.namespace_url(repository)
      end
    end)
    involved = namespace.namespace_url(current) || moves.any? do |move|
      move.values_at("previous_repository", "repository").any? { |repository| namespace.namespace_url(repository) }
    end
    return unless involved

    releases = Array(catalog_metadata["release_fields"]).filter_map do |fields|
      registry, version, tree = fields.values_at("registry", "version", "tree")
      project = fields["project"]
      next unless project&.fetch("authors", nil).present? && project["blob"].to_s.match?(/\A[a-f0-9]{40}\z/) &&
        !release_identity_conflict(registry, version, tree) &&
        build_registrations(version).any? { |entry|
          entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
        }

      fields.slice("registry", "version", "tree", "observed_at").merge(project.slice("authors", "path", "blob"))
    end
    return if releases.empty? && moves.empty?

    { package: self, moves: moves.sort_by { |row| row["observed_at"].to_s }, releases: releases }
  end

  def self.activity_repository(value)
    url = value.to_s.sub(%r{/+\z}, "").delete_suffix(".git")
    uri = URI.parse(url)
    url if uri.is_a?(URI::HTTPS) && uri.host.present? && uri.path.count("/") >= 2 &&
      [uri.userinfo, uri.query, uri.fragment].all?(&:nil?)
  rescue URI::InvalidURIError
    nil
  end

  delegate :activity_repository, to: :class

  def publisher_identity_differs?
    catalog_metadata["readme_source_conflict"].present? ||
      catalog_metadata.dig("registry_source_observation", "status") == "current_project_differs"
  end

  def self.repository_activity_at(source, alternate = nil)
    return unless source

    root = CatalogCacheVersion.data_root.to_s
    [source, activity_repository(alternate)].compact.uniq.each do |url|
      next unless source.casecmp?(url)

      path = File.join(root, "repository-activity", "#{Digest::SHA256.hexdigest(url)}.json")
      next unless File.file?(path)

      payload = File.binread(path, 4097)
      next if payload.bytesize > 4096

      row = JSON.parse(payload)
      next unless row.is_a?(Hash)
      # Older mirror receipts use the normalized source digest as their key.
      recorded_source = activity_repository(row.fetch("source", url))
      next unless recorded_source&.casecmp?(url) && row["revision"].to_s.match?(/\A[a-f0-9]{40}\z/)

      start, finish, observed = row.values_at("start", "end_exclusive", "observed_at")
      next unless [start, finish, observed].all? { |value| value.is_a?(String) }
      first = Date.iso8601(start)
      ending = Date.iso8601(finish)
      next unless first.monday? && ending == first + 84 && Time.iso8601(observed).utc.to_date >= ending

      weeks = row["weekly_commits"]
      next unless weeks.is_a?(Array) && weeks.size == 12 && weeks.all? { |count| count.is_a?(Integer) && count >= 0 }

      return row.merge("source" => url)
    rescue JSON::ParserError, ArgumentError, Errno::ENOENT
      next
    end
    nil
  end
  private :activity_repository, :publisher_identity_differs?

  def registry_deprecations
    catalog_metadata.fetch("registrations", []).filter_map do |registration|
      observation = registration["deprecation"]
      observation.merge("registry" => registration.fetch("registry")) if observation
    end
  end

  def catalog_build(version = catalog_metadata["latest_version"])
    julia = ENV.fetch("JULIAPACKAGES_CENSUS_JULIA", "1.13.5")
    if uuid && version.to_s.match?(/\A[\w.+-]+\z/) && julia.match?(/\A\d+\.\d+\.\d+\z/)
      root = CatalogCacheVersion.data_root.to_s
      path = File.join(root, "build-census", "julia-#{julia}", "#{uuid}-#{version}.json")
      if File.file?(path)
        observation = JSON.parse(File.read(path))
        if observation.values_at("name", "uuid", "version", "julia") == [name, uuid, version, julia]
          return observation.merge("observed_at" => observation["observed_at"] || File.mtime(path).utc.iso8601)
        end
      end
    end
    build = catalog_metadata["build"]
    build if build && build["version"] == version
  rescue JSON::ParserError, Errno::ENOENT
    nil
  end

  def runtime_observations(version = catalog_metadata["latest_version"], registry: nil, tree: nil)
    return [] unless version

    catalog_metadata.fetch("runtime_observations", []).select do |row|
      row.values_at("uuid", "name", "version") == [uuid, name, version] &&
        (!registry || row.values_at("registry", "tree") == [registry, tree]) &&
        build_registrations(version).any? { |entry|
          row.values_at("registry", "tree") == [entry.dig("registry", "uuid"), entry.dig("versions", version, "git-tree-sha1")]
        }
    end
  end

  def verified_install_command(build = catalog_build)
    return if julia_runtime? || stdlib || reviewed_release_blocks_install?
    return unless build&.fetch("install", false) && build["version"] == catalog_metadata["latest_version"]
    return unless registered? && uuid

    registrations = install_registrations(build["version"])
    trees = build_registrations(build["version"]).map { |entry| entry.dig("versions", build["version"], "git-tree-sha1") }.compact.uniq
    return if build_source_scope(build) == "tree_conflict" || trees.many?

    arguments = ["name=" + julia_literal(name), "uuid=" + julia_literal(uuid),
                 "version=v" + julia_literal(build.fetch("version"))]
    add = "Pkg.add(" + arguments.join(", ") + ")"
    return add if registrations.any? { |record| record.dig("registry", "name") == "General" }

    registry = build_registrations(build["version"]).first&.fetch("registry")
    return unless registry && build_source_scope(build) == "exact_tree_matched"

    runtime = runtime_observations(build["version"], registry: registry["uuid"], tree: trees.first).find do |entry|
      entry["runtime_status"] == "verified" && entry["environment_current"] &&
        build["platform"].present? && entry.values_at("julia", "platform") == build.values_at("julia", "platform")
    end
    "#{registry_setup(registry)}\n#{add}" if runtime && registry["url"].present?
  end

  def unresolved_source?
    catalog_metadata.dig("source_authority", "status") == "unresolved"
  end

  def matched_source_claim(query)
    return unless try(:search_reason) == "Exact disputed source claim"

    name = query.to_s.strip.downcase.delete_suffix(".jl")
    catalog_metadata.dig("source_authority", "claims").find do |claim|
      claim["name"].to_s.downcase == name && claim["revision"].to_s.match?(/\A[a-f0-9]{40}\z/)
    end
  end

  def verification_scope
    return "legacy" unless uuid
    return "registry" if registered?
    return "shipped_runtime" if stdlib
    return "observed_uuid" if unresolved_source? || repository_url.blank?

    "source_location"
  end

  def support_scope
    return "Julia runtime" if julia_runtime?

    paths = build_registrations(catalog_metadata["latest_version"]).pluck("subdir").uniq
    return unless paths.one?

    case paths.first.to_s.split("/").first
    when "example", "examples" then "Registered example project"
    when "test", "tests" then "Registered test project"
    end
  end

  def license_evidence
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    releases = catalog_metadata.fetch("release_fields", []).select do |row|
      row["license_files"].present? && row["version"] == version &&
        !release_identity_conflict(*row.values_at("registry", "version", "tree")) && registrations.any? do |entry|
        row.values_at("registry", "tree") == [entry.dig("registry", "uuid"), entry.dig("versions", version, "git-tree-sha1")]
      end
    end
    declarations = releases.flat_map { |row| row.fetch("license_files").filter_map { |file|
      file["declaration"]&.merge(row.slice("registry", "version", "tree", "source"), file.slice("path", "blob"))
    } }
    identifiers = declarations.pluck("declared_identifier").uniq
    {
      forge: catalog_metadata.dig("forge", "licenseInfo"),
      releases: releases.map { |row| row.slice("registry", "version", "tree", "source", "license_files") },
      declaration: (declarations.first if identifiers.one?)
    }
  end

  def build_registrations(version)
    catalog_metadata.fetch("registrations", []).select do |entry|
      release = entry.dig("versions", version)
      release && release["git-tree-sha1"].present? && !release["yanked"]
    end
  end

  def selected_build_tree(version)
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    selected&.dig("versions", version, "git-tree-sha1")
  end

  def build_source_scope(build, tree: selected_build_tree(build&.fetch("version", nil)))
    return "pending" unless build

    return "version_only" unless build["source_tree"].present? && tree.present?

    build["source_tree"] == tree ? "exact_tree_matched" : "tree_conflict"
  end

  def build_status(build)
    return "Pending" unless build
    return "Timed out" if build["failure_class"] == "timeout"
    return "Infrastructure error" if build["failure_class"].present? && build["failure_phase"].blank?
    return "Failed at #{build['failure_phase']}" if build["failure_phase"].present?
    return "Loaded" if build["load"] == true

    "Incomplete"
  end

  def build_phase_status(build, phase)
    return "Passed" if build&.fetch(phase, nil) == true
    return build["failure_class"] == "timeout" ? "Timed out" : "Failed" if build&.fetch("failure_phase", nil) == phase

    build ? "Unmeasured" : "Pending"
  end

  # A version discrepancy does not imply a different package UUID.
  RELEASE_VERSION_NOTES = JSON.parse(Rails.root.join("db/release_project_versions.json").read, freeze: true)
    .group_by { |note| note.fetch("uuid") }.freeze

  def release_version_notes
    RELEASE_VERSION_NOTES.fetch(uuid, []).select do |note|
      note["name"] == name && catalog_metadata.fetch("registrations", []).any? do |entry|
        entry.dig("registry", "uuid") == note["registry"] &&
          entry.dig("versions", note["version"], "git-tree-sha1") == note["tree"] &&
          !release_identity_conflict(note["registry"], note["version"], note["tree"])
      end
    end
  end

  def reviewed_release_blocks_install?
    version = catalog_metadata["latest_version"]
    return catalog_metadata["readme_source_conflict"].present? if version.blank?

    selected_release_identity_conflict.present?
  end

  def selected_release_identity_conflict
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    selected && release_identity_conflict(selected.dig("registry", "uuid"), version,
                                          selected.dig("versions", version, "git-tree-sha1"))
  end

  def catalog_package_declared_by_archive(conflict)
    declared_uuid = conflict&.fetch("declared_uuid", nil)
    return unless declared_uuid.is_a?(String) && PackageSearch::UUID.match?(declared_uuid)
    return if declared_uuid.casecmp?(uuid.to_s)

    Package.find_by(uuid: declared_uuid)
  end

  def release_identity_conflict(registry, version, tree)
    return unless registry.present? && version.present? && tree.present?

    catalog_metadata.fetch("release_identity_conflicts", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [registry, version, tree]
    end || begin
      legacy = catalog_metadata.dig("readme_source_conflict", "release_project_conflict")
      if legacy&.values_at("registry", "release", "tree") == [registry, version, tree]
        legacy.merge("version" => version, "declared_uuid" => legacy["project_uuid"], "declared_name" => legacy["project_name"])
      end
    end
  end

  def self.release_identity_conflict_sql(owner, registry, version, tree)
    metadata = "#{owner}.catalog_metadata"
    <<~SQL.squish
      (#{metadata}->'release_identity_conflicts' @> jsonb_build_array(
        jsonb_build_object('registry', #{registry}, 'version', #{version}, 'tree', #{tree}))
       OR ARRAY[#{metadata} #>> '{readme_source_conflict,release_project_conflict,registry}',
                #{metadata} #>> '{readme_source_conflict,release_project_conflict,release}',
                #{metadata} #>> '{readme_source_conflict,release_project_conflict,tree}'] = ARRAY[#{registry}, #{version}, #{tree}])
    SQL
  end

  def documented_examples(include_history: false, runtime: nil, platform: nil)
    current = catalog_metadata["documented_example"]
    history = catalog_metadata["historical_documented_examples"] if include_history
    entries = [current, *history].compact.filter_map do |entry|
      next if release_identity_conflict(*entry.values_at("registry", "version", "tree"))

      example_observation(entry, runtime: runtime, platform: platform) ? entry : entry.except("observation")
    end
    entries.unshift(indexed_documented_example) if current.blank? && uuid.present? && persisted?
    entries.compact
  end

  def example_observation(example, runtime: nil, platform: nil)
    observation = example["observation"]
    return unless observation && observation["julia"].present? && observation["platform"].present?
    return if (runtime && observation["julia"] != runtime) || (platform && observation["platform"] != platform)

    if example["scope"] == "shipped_runtime"
      module_blob = stdlib&.fetch("module_blob", nil) || catalog_metadata.dig("description_evidence", "module_blob")
      return observation if stdlib && module_blob.present? && example["module_blob"] == module_blob &&
        observation.values_at("julia", "julia_runtime_commit") == stdlib.values_at("julia_version", "julia_commit")
      return
    end

    registry, version, tree = example.values_at("registry", "version", "tree")
    return unless (!example["uuid"] || example["uuid"] == uuid) && tree.to_s.match?(/\A[a-f0-9]{40}\z/) &&
      build_registrations(version).any? { |entry|
        entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
      }

    release = observation["release"]
    if release
      return unless observation["state"] == "verified" &&
        release.values_at("uuid", "version", "tree") == [uuid, version, tree] &&
        (!release["registry"] || release["registry"] == registry)
      return if observation["example_sha256"] && Digest::SHA256.hexdigest(example["code"].to_s) != observation["example_sha256"]
    else
      return unless observation["assertion"].present? && observation["observed_on"].present?
    end
    observation
  end

  def indexed_documented_example
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    scope = if selected
      registry = selected.dig("registry", "uuid")
      tree = selected.dig("versions", version, "git-tree-sha1")
      EvidencePassage.attributable.where(package_uuid: uuid, tree: tree)
        .where("locator->>'registry' = ? AND locator->>'version' = ?", registry, version)
    elsif !registered?
      EvidencePassage.current_source_passages(self.class.where(id: id))
    else
      return
    end
    subdir = selected&.fetch("subdir", nil) || catalog_metadata["subdir"]
    order = [Arel.sql("locator->>'path', (locator->>'first_line')::integer, evidence_passages.id")]
    if subdir.present?
      order.unshift(Arel.sql("starts_with(locator->>'path', ?) DESC", "#{subdir}/"))
    end
    passage = scope.where(kind: "example")
      .where("locator->>'path' ~* ?", "(^|/)(docs/|README([.]|$))")
      .where("jsonb_typeof(locator->'first_line') = 'number' AND jsonb_typeof(locator->'last_line') = 'number'")
      .order(*order).limit(12).find do |entry|
      entry.evidence_kind == "example"
    end
    return unless passage

    locator = passage.locator
    locator.slice("registry", "version", "path", "blob", "commit").merge(
      "uuid" => uuid, "tree" => passage.tree, "code" => passage.excerpt,
      "source" => passage.public_source || Rails.application.routes.url_helpers.evidence_path(passage.id),
      "lines" => locator.values_at("first_line", "last_line"))
  end

  def registered_release_tag(registry: nil, version: catalog_metadata["latest_version"], tree: nil)
    evidence = catalog_metadata["registered_release_tag"]
    return unless evidence && evidence["version"] == version
    return if registry && evidence["registry"] != registry
    return if tree && evidence["tree"] != tree

    declaration = catalog_metadata.fetch("registrations", []).find do |entry|
      entry.dig("registry", "uuid") == evidence["registry"]
    end&.dig("versions", version)
    evidence if declaration && declaration["git-tree-sha1"] == evidence["tree"] && !declaration["yanked"]
  end

  def latest_repository_release_date
    return if catalog_metadata["subdir"].present?

    catalog_metadata.dig("forge", "latestRelease", "publishedAt").to_s[/\A\d{4}-\d{2}-\d{2}/]
  end

  # Legacy records can omit the version index. An explicit empty index is evidence.
  def install_registrations(version = nil)
    catalog_metadata.fetch("registrations", []).select do |entry|
      versions = entry["versions"]
      next true unless versions

      version ? (versions[version] && !versions[version]["yanked"]) : versions.any? { |_, release| !release["yanked"] }
    end
  end

  PACKAGE_MODE = JSON.parse(Rails.root.join("config/package_mode.json").read, freeze: true)

  def general_shortcut_commands
    return [] if stdlib || julia_runtime? || reviewed_release_blocks_install?
    return [] unless registered? && name.match?(/\A[A-Za-z][A-Za-z0-9_]*\z/)

    registrations = catalog_metadata.fetch("registrations", [])
    return [] unless registrations.empty? || install_registrations.any? { |record| record.dig("registry", "name") == "General" }

    [format(PACKAGE_MODE.fetch("command"), name: name), "using Pkg; Pkg.add(#{julia_literal(name)})"]
  end

  def install_command
    return if julia_runtime? || reviewed_release_blocks_install?

    if (shipped = stdlib)
      return "julia --startup-file=no -e '@assert VERSION == v\"#{shipped.fetch('julia_version')}\"; empty!(LOAD_PATH); push!(LOAD_PATH, \"@stdlib\"); using #{name}'"
    end

    registrations = install_registrations
    return if registrations.empty? && catalog_metadata["registrations"].present?

    general = registrations.any? { |record| record.dig("registry", "name") == "General" }
    return "Pkg.add(name=" + julia_literal(name) + ", uuid=" + julia_literal(uuid) + ")" if general && uuid
    return "Pkg.add(" + julia_literal(name) + ")" if registered && registrations.empty?

    if (registry = registrations.first&.fetch("registry", nil)) && registry["url"].present?
      return "#{registry_setup(registry)}\nPkg.add(name=#{julia_literal(name)}, uuid=#{julia_literal(uuid)})"
    end

    recipe = source_install_recipe
    return unless recipe

    arguments = recipe.slice("name", "uuid", "url", "rev", "subdir").compact.map { |key, value| "#{key}=#{julia_literal(value)}" }
    "Pkg.add(Pkg.PackageSpec(" + arguments.join(", ") + "))"
  end

  def registry_setup(registry)
    url = julia_literal(registry.fetch("url"))
    # GenAstro's published installation instructions add General for dependencies.
    if registry["uuid"] == "ddc933a4-c310-44a3-8ada-c87ff420b2dd"
      return "Pkg.Registry.add([Pkg.RegistrySpec(name=\"General\"), Pkg.RegistrySpec(url=#{url})])"
    end

    "Pkg.Registry.add(url=#{url})"
  end
  private :registry_setup

  def release_apps(fields, registration)
    declaration = fields&.fetch("pkg_apps", nil)
    return unless declaration.present?

    registry, version, tree = fields.values_at("registry", "version", "tree")
    return if release_identity_conflict(registry, version, tree)
    release = registration.fetch("versions").fetch(version)
    trees = build_registrations(version).map { |entry| entry.dig("versions", version, "git-tree-sha1") }.uniq
    recipe = if registry == "23338594-aafe-5451-b93e-139f81909106" && !release["yanked"] && trees == [tree]
      "import Pkg\nPkg.Apps.add(uuid=#{julia_literal(uuid)}, version=VersionNumber(#{julia_literal(version)}))"
    end
    declaration.merge("registry" => registry, "version" => version, "tree" => tree,
      "source" => fields.fetch("source"), "install_recipe" => recipe, "execution" => "unmeasured")
  end

  def current_apps
    version = catalog_metadata["latest_version"]
    catalog_metadata.fetch("release_fields", []).filter_map do |fields|
      next unless fields["version"] == version && fields["pkg_apps"]

      registration = catalog_metadata.fetch("registrations", []).find do |entry|
        release = entry.dig("versions", version)
        entry.dig("registry", "uuid") == fields["registry"] &&
          release&.fetch("git-tree-sha1") == fields["tree"] && !release["yanked"]
      end
      release_apps(fields, registration) if registration
    end
  end

  SOURCE_ENTRY_REVIEWS = JSON.parse(Rails.root.join("config/source_entry_reviews.json").read, freeze: true)

  def source_entry_issue
    review = SOURCE_ENTRY_REVIEWS[uuid]
    return unless review && !registered? && !unresolved_source? && !fixture_excluded?
    return if catalog_metadata["registrations"].present? || stdlib
    return unless review["subdir"].presence == catalog_metadata["subdir"].presence
    return unless review.values_at("name", "repository") == [name, repository_url]
    return unless review["revision"] == catalog_metadata.dig("forge", "defaultBranchRef", "target", "oid")

    proof = catalog_metadata["project_declarations"]
    return if proof.is_a?(Hash) && proof["revision"].present? && proof["revision"] != review["revision"]

    observed_project_blob = catalog_metadata["project_blob"].presence ||
      (proof.is_a?(Hash) && proof["project_blob"].presence)
    return if review["project_blob"].present? && observed_project_blob.present? &&
      observed_project_blob != review["project_blob"]
    return if review["module_blob"].present? && catalog_metadata["module_oid"].present? &&
      catalog_metadata["module_oid"] != review["module_blob"]

    source = "#{repository_url}/tree/#{review.fetch('revision')}"
    source = "#{source}/#{review['subdir']}" if review["subdir"].present?
    review.merge("source" => source)
  end

  def source_install_recipe
    return if source_entry_issue
    return if julia_runtime? || registered? || stdlib || fixture_excluded? || catalog_metadata.key?("fixture_exclusion")
    return if unresolved_source? || catalog_metadata.dig("project_declarations", "scope") == "verified_workspace_commit"
    origin = repository_url.to_s.match(%r{\Ahttps://([a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/([a-zA-Z0-9_~./-]+)\z})
    return if !origin || origin[1].downcase.end_with?(".local", ".internal", ".localhost") ||
      origin[2].split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) }

    subdir = catalog_metadata["subdir"].presence
    return if subdir && (!subdir.is_a?(String) || !subdir.match?(%r{\A[A-Za-z0-9_. /-]+\z}) ||
                         subdir.split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) })

    proof = catalog_metadata["project_declarations"]
    if proof.is_a?(Hash) && proof["scope"] == "verified_repository_commit"
      return if proof.key?("uuid") && proof["uuid"] != uuid
      return if proof.key?("name") && proof["name"] != name

      revision = proof["revision"] if proof.values_at("repository", "subdir") == [repository_url, subdir] &&
        proof["revision"].to_s.match?(/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/)
    end
    url = repository_url
    if revision && url.match?(%r{\Ahttps://gitlab\.emse\.fr/pierrat/[a-zA-Z0-9_-]+\.jl\z})
      url += ".git"
    end
    { "name" => name, "uuid" => uuid, "url" => url, "rev" => revision, "subdir" => subdir,
      "status" => revision ? "verified_commit" : "moving_checkout" }
  end

  def stdlib
    catalog_metadata["stdlib"]
  end

  def documentation_url
    shipped_manual = stdlib&.fetch("documentation")
    return shipped_manual if shipped_manual && shipped_manual != stdlib["source"]

    catalog_metadata.fetch("documentation_evidence", []).find { |entry| entry["role"] == "manual" }&.fetch("url")
  end

  def official_advisory_status(registry, version, tree)
    feed = catalog_metadata["official_advisories"]
    release = feed&.dig("releases", version)
    return unless tree && release && release["tree"] == tree && registry == feed["registry"]

    {
      version: version, tree: tree, registry: registry, source: feed["source"], observed_at: feed["observed_at"],
      registry_generation: feed["registry_generation"], source_revision: feed["source_revision"],
      feed_sha256: feed["feed_sha256"],
      match_status: if release["advisory_ids"].present?
        "matched"
      elsif feed["identity_review"].present?
        "identity_review"
      elsif feed["unclassified"].present?
        "incomplete_ranges"
      else
        "no_matching_advisory"
      end,
      advisories: release["advisory_ids"].map { |id| feed.fetch("advisories").fetch(id).merge("id" => id) },
      withdrawn: feed.fetch("withdrawn").map { |id, value| value.merge("id" => id) },
      unsupported_ranges: feed.fetch("unclassified").map { |id, value| value.merge("id" => id) },
      identity_review: feed.fetch("identity_review", {}).map { |id, value| value.merge("id" => id) }
    }
  end

  def latest_official_advisory_status
    registry = catalog_metadata.dig("official_advisories", "registry")
    return unless registry

    version = catalog_metadata["latest_version"]
    entry = catalog_metadata.fetch("registrations").find { |item| item.dig("registry", "uuid") == registry }
    official_advisory_status(registry, version, entry&.dig("versions", version, "git-tree-sha1"))
  end

  def advisory_status(registry, version, tree)
    pilot = catalog_metadata["advisory_pilot"]
    release = pilot&.dig("releases", version)
    return unless tree && release && release["tree"] == tree && registry == pilot["registry"]

    { version: version, tree: tree, registry: registry, source: pilot["source"], observed_at: pilot["observed_at"],
      feed_sha256: pilot["feed_sha256"],
      advisories: release["advisory_ids"].map { |id| pilot.fetch("advisories").fetch(id).merge("id" => id) } }
  end

  def latest_advisory_status
    registry = catalog_metadata.dig("advisory_pilot", "registry")
    return unless registry

    version = catalog_metadata["latest_version"]
    registration = catalog_metadata.fetch("registrations").find { |entry| entry.dig("registry", "uuid") == registry }
    advisory_status(registry, version, registration&.dig("versions", version, "git-tree-sha1"))
  end

  def stdlib_match
    return unless has_attribute?(:stdlib_symbol_key) && stdlib_symbol_key

    stdlib_symbol(stdlib_symbol_key)
  end

  def self.with_stdlib_symbol(query)
    return none unless query.match?(/\A[\p{L}_][\p{L}\p{N}_]*\.(?:@?[\p{L}_][\p{L}\p{N}_]*!?|:[^\s]+?)(?:-tuple\{.*\})?\z/i)

    binding = query.downcase.split("-tuple{", 2).first
    records = where("packages.catalog_metadata->'stdlib'->'symbols'->? IS NOT NULL", binding)
    namespace = binding.split(".", 2).first
    records = records.where("lower(packages.name) = ?", namespace) unless %w[base core].include?(namespace)
    if binding != query.downcase
      records = records.where(<<~SQL.squish, binding, binding, query.downcase)
        EXISTS (SELECT 1 FROM jsonb_array_elements(
          COALESCE(packages.catalog_metadata->'stdlib'->'symbols'->?->'overloads', '[]'::jsonb) ||
          jsonb_path_query_array(packages.catalog_metadata->'stdlib'->'symbols'->?, '$.case_variants[*].overloads[*]')
        ) AS overload
                WHERE lower(overload->>'anchor') = ?)
      SQL
    end
    records
  end

  def stdlib_symbol(query)
    binding = query.sub(/-tuple\{.*\}\z/i, "")
    record = stdlib&.dig("symbols", binding.downcase)
    return unless record

    record = record.fetch("case_variants", []).find { |variant| variant["symbol"] == binding } || record
    if binding != query
      selected = record.fetch("overloads", []).find { |overload| overload["anchor"].casecmp?(query) }
      return unless selected

      record = record.merge("source" => selected["url"], "signature" => selected["signature"])
    end
    record.merge("uuid" => uuid, "name" => name, "url" => record["source"])
  end

  private

  def julia_literal(value)
    value.to_json.gsub("$") { '\$' }
  end
end
