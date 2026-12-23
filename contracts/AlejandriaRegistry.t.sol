// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AlejandriaRegistry} from "./AlejandriaRegistry.sol";
import {Test, Vm} from "forge-std/Test.sol";

contract AlejandriaRegistryTest is Test {

    AlejandriaRegistry registry;

    address admin   = address(1);
    address alice   = address(2);
    address bob     = address(3);

    bytes32 constant HASH_A = keccak256("documento-tesis-alice");
    bytes32 constant HASH_B = keccak256("documento-articulo-bob");

    string constant DOI_A = "10.1234/test-a";
    string constant DOI_B = "10.5678/test-b";

    string[] emptyNames;
    address[] emptyAddrs;

    function setUp() public {
        vm.prank(admin);
        registry = new AlejandriaRegistry();
    }

    // --- register ---

    function test_Register_AssignsSequentialId() public {
        vm.startPrank(alice);
        uint256 id1 = _registerDefault(HASH_A);
        uint256 id2 = _registerDefault(keccak256("otro-doc"));
        vm.stopPrank();

        assertEq(id1, 1);
        assertEq(id2, 2);
        assertEq(registry.totalPublications(), 2);
    }

    function test_Register_StoresMetadata() public {
        vm.prank(alice);
        string[] memory names = new string[](1);
        names[0] = "Alice";
        address[] memory addrs = new address[](1);
        addrs[0] = alice;

        uint256 id = registry.register(
            AlejandriaRegistry.RegisterParams({
                title:            "Mi Tesis",
                authorNames:      names,
                authorAddresses:  addrs,
                pubType:          AlejandriaRegistry.PublicationType.THESIS,
                contentHash:      HASH_A,
                institution:      "UNAM",
                doi:              DOI_A,
                ipfsHash:         "QmHash123"
            })
        );

        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.title, "Mi Tesis");
        assertEq(pub.authorNames[0], "Alice");
        assertEq(pub.authorAddresses[0], alice);
        assertEq(uint8(pub.pubType), uint8(AlejandriaRegistry.PublicationType.THESIS));
        assertEq(pub.contentHash, HASH_A);
        assertEq(pub.institution, "UNAM");
        assertEq(pub.doi, DOI_A);
        assertEq(pub.ipfsHash, "QmHash123");
        assertEq(pub.registrant, alice);
        assertTrue(pub.isActive);
    }

    function test_Register_EmitEvent() public {
        vm.expectEmit(true, true, true, true);
        emit AlejandriaRegistry.PublicationRegistered(
            1, alice, HASH_A, AlejandriaRegistry.PublicationType.ARTICLE
        );
        vm.prank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title:           "Articulo de prueba",
                authorNames:     emptyNames,
                authorAddresses: emptyAddrs,
                pubType:         AlejandriaRegistry.PublicationType.ARTICLE,
                contentHash:     HASH_A,
                institution:     "",
                doi:             "",
                ipfsHash:        ""
            })
        );
    }

    function test_Register_RevertOn_EmptyTitle() public {
        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.EmptyTitle.selector);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: HASH_A, institution: "", doi: "", ipfsHash: ""
            })
        );
    }

    function test_Register_RevertOn_ZeroHash() public {
        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.InvalidContentHash.selector);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Titulo", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: bytes32(0), institution: "", doi: "", ipfsHash: ""
            })
        );
    }

    function test_Register_RevertOn_DuplicateHash() public {
        vm.startPrank(alice);
        _registerDefault(HASH_A);
        vm.expectRevert(
            abi.encodeWithSelector(
                AlejandriaRegistry.ContentHashAlreadyRegistered.selector,
                HASH_A
            )
        );
        _registerDefault(HASH_A);
        vm.stopPrank();
    }

    function test_Register_RevertOn_DuplicateDoi() public {
        vm.startPrank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Doc A", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: HASH_A, institution: "", doi: DOI_A, ipfsHash: ""
            })
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                AlejandriaRegistry.DoiAlreadyRegistered.selector,
                DOI_A
            )
        );
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Doc B", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: HASH_B, institution: "", doi: DOI_A, ipfsHash: ""
            })
        );
        vm.stopPrank();
    }

    function test_Register_AllowsEmptyDoi() public {
        vm.startPrank(alice);
        _registerDefault(HASH_A);           // doi = ""
        _registerDefault(HASH_B);           // doi = "", no debe fallar
        vm.stopPrank();
        assertEq(registry.totalPublications(), 2);
    }

    // --- getByHash ---

    function test_GetByHash_ReturnsPublication() public {
        vm.prank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Tesis Hash", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.THESIS,
                contentHash: HASH_A, institution: "", doi: "", ipfsHash: ""
            })
        );

        AlejandriaRegistry.Publication memory pub = registry.getByHash(HASH_A);
        assertEq(pub.title, "Tesis Hash");
        assertEq(pub.contentHash, HASH_A);
        assertEq(uint8(pub.pubType), uint8(AlejandriaRegistry.PublicationType.THESIS));
    }

    function test_GetByHash_RevertOn_UnknownHash() public {
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, HASH_B)
        );
        registry.getByHash(HASH_B);
    }

    function test_GetByHash_WorksForRevokedPublication() public {
        vm.startPrank(alice);
        uint256 id = _registerDefault(HASH_A);
        registry.revoke(id);
        vm.stopPrank();

        AlejandriaRegistry.Publication memory pub = registry.getByHash(HASH_A);
        assertFalse(pub.isActive);
        assertEq(pub.contentHash, HASH_A);
    }

    // --- getByDoi ---

    function test_GetByDoi_ReturnsPublication() public {
        vm.prank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Articulo DOI", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.ARTICLE,
                contentHash: HASH_A, institution: "", doi: DOI_A, ipfsHash: ""
            })
        );

        AlejandriaRegistry.Publication memory pub = registry.getByDoi(DOI_A);
        assertEq(pub.title, "Articulo DOI");
        assertEq(pub.doi, DOI_A);
        assertEq(uint8(pub.pubType), uint8(AlejandriaRegistry.PublicationType.ARTICLE));
    }

    function test_GetByDoi_RevertOn_UnknownDoi() public {
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiNotFound.selector, DOI_B)
        );
        registry.getByDoi(DOI_B);
    }

    function test_GetByDoi_WorksForRevokedPublication() public {
        vm.startPrank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Publicacion revocada", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: HASH_A, institution: "", doi: DOI_A, ipfsHash: ""
            })
        );
        registry.revoke(1);
        vm.stopPrank();

        AlejandriaRegistry.Publication memory pub = registry.getByDoi(DOI_A);
        assertFalse(pub.isActive);
        assertEq(pub.doi, DOI_A);
    }

    // --- revoke ---

    function test_Revoke_DeactivatesPublication() public {
        vm.startPrank(alice);
        uint256 id = _registerDefault(HASH_A);
        registry.revoke(id);
        vm.stopPrank();

        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertFalse(pub.isActive);
    }

    function test_Revoke_RevertOn_AlreadyRevoked() public {
        vm.startPrank(alice);
        uint256 id = _registerDefault(HASH_A);
        registry.revoke(id);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationInactive.selector, id)
        );
        registry.revoke(id);
        vm.stopPrank();
    }

    // --- transferRegistration ---

    function test_TransferRegistration_RevertOn_ZeroAddress() public {
        vm.prank(alice);
        uint256 id = _registerDefault(HASH_A);

        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.ZeroAddress.selector);
        registry.transferRegistration(id, address(0));
    }

    // --- transferAdmin ---

    function test_TransferAdmin() public {
        vm.prank(admin);
        registry.transferAdmin(bob);
        assertEq(registry.admin(), bob);
    }

    function test_TransferAdmin_RevertOn_NonAdmin() public {
        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.NotAuthorized.selector);
        registry.transferAdmin(alice);
    }

    // --- getPublication errors ---

    function test_GetPublication_RevertOn_InvalidId() public {
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, 99)
        );
        registry.getPublication(99);
    }

    // --- fuzz ---

    function testFuzz_Register_UniqueHashes(bytes32 h1, bytes32 h2) public {
        vm.assume(h1 != bytes32(0) && h2 != bytes32(0) && h1 != h2);
        vm.startPrank(alice);
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Doc 1", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: h1, institution: "", doi: "", ipfsHash: ""
            })
        );
        registry.register(
            AlejandriaRegistry.RegisterParams({
                title: "Doc 2", authorNames: emptyNames, authorAddresses: emptyAddrs,
                pubType: AlejandriaRegistry.PublicationType.OTHER,
                contentHash: h2, institution: "", doi: "", ipfsHash: ""
            })
        );
        vm.stopPrank();

        assertEq(registry.totalPublications(), 2);
    }

    // --- register / totalPublications: Zero ---

    function test_TotalPublications_ZeroRegistrations_ReturnsZero() public view {
        assertEq(registry.totalPublications(), 0);
    }

    function test_GetPublication_RevertWhen_NoRegistrations() public {
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, 1)
        );
        registry.getPublication(1);
    }

    // --- register / totalPublications: One ---

    function test_Register_Success_IncrementsCounter() public {
        assertEq(registry.totalPublications(), 0);
        vm.prank(alice);
        uint256 id = _registerDefault(HASH_A);
        assertEq(id, 1);
        assertEq(registry.totalPublications(), 1);
    }

    function test_TotalPublications_OneRegistration_ReturnsOne() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        assertEq(registry.totalPublications(), 1);
    }

    function test_GetPublication_ExistingId_ReturnsPublication() public {
        vm.prank(alice);
        uint256 id = _register(HASH_A, "Tesis por id", DOI_A, "QmCid");

        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.id, id);
        assertEq(pub.title, "Tesis por id");
        assertEq(pub.contentHash, HASH_A);
        assertEq(pub.doi, DOI_A);
        assertEq(pub.ipfsHash, "QmCid");
        assertEq(pub.registrant, alice);
        assertEq(pub.registrationDate, block.timestamp);
        assertTrue(pub.isActive);
    }

    // --- register / totalPublications: Many ---

    function test_TotalPublications_ThreeRegistrations_ReturnsThree() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        vm.prank(bob);
        _registerDefault(HASH_B);
        vm.prank(alice);
        _registerDefault(keccak256("tercer-doc"));
        assertEq(registry.totalPublications(), 3);
    }

    function test_Register_Many_EachIsRetrievableByIdHashAndDoi() public {
        bytes32[3] memory hashes = [HASH_A, HASH_B, keccak256("tercer-doc")];
        string[3] memory dois = [DOI_A, DOI_B, "10.0000/test-c"];
        address[3] memory senders = [alice, bob, alice];

        for (uint256 i = 0; i < 3; i++) {
            vm.prank(senders[i]);
            uint256 id = _register(hashes[i], "Publicacion", dois[i], "");
            assertEq(id, i + 1);
        }

        for (uint256 i = 0; i < 3; i++) {
            uint256 id = i + 1;
            assertEq(registry.getPublication(id).contentHash, hashes[i]);
            assertEq(registry.getPublication(id).registrant, senders[i]);
            assertEq(registry.getByHash(hashes[i]).id, id);
            assertEq(registry.getByDoi(dois[i]).id, id);
        }
    }

    // --- getPublication: Boundaries ---

    function test_GetPublication_RevertWhen_IdIsZero() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, 0)
        );
        registry.getPublication(0);
    }

    function test_GetPublication_RevertWhen_IdIsCountPlusOne() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        registry.getPublication(1); // último id válido
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, 2)
        );
        registry.getPublication(2);
    }

    // --- register: Exceptions (un registro fallido no altera el estado) ---

    function test_Register_FailedRegistration_DoesNotChangeCounter() public {
        vm.startPrank(alice);
        _registerDefault(HASH_A);

        vm.expectRevert(AlejandriaRegistry.EmptyTitle.selector);
        _register(HASH_B, "", "", "");
        vm.expectRevert(AlejandriaRegistry.InvalidContentHash.selector);
        _register(bytes32(0), "Titulo", "", "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _registerDefault(HASH_A);
        vm.stopPrank();

        assertEq(registry.totalPublications(), 1);
    }

    /// _publications, _hashToId y _doiToId son privados: se verifica que no
    /// crecieron comprobando que el id, el hash y el DOI del intento fallido
    /// siguen sin poder encontrarse.
    function test_Register_FailedOnEmptyTitle_DoesNotGrowMappings() public {
        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.EmptyTitle.selector);
        _register(HASH_B, "", DOI_B, "");
        _assertNotIndexed(1, HASH_B, DOI_B);
    }

    function test_Register_FailedOnDuplicateHash_DoesNotGrowMappings() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _register(HASH_A, "Copia", DOI_B, "");
        vm.stopPrank();

        _assertNotIndexed(2, bytes32(0), DOI_B);
        assertEq(registry.getByHash(HASH_A).title, "Original");
    }

    function test_Register_FailedOnDuplicateDoi_DoesNotGrowMappings() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiAlreadyRegistered.selector, DOI_A)
        );
        _register(HASH_B, "Copia", DOI_A, "");
        vm.stopPrank();

        _assertNotIndexed(2, HASH_B, "");
        assertEq(registry.getByDoi(DOI_A).contentHash, HASH_A);
    }

    // --- register: Exceptions (duplicados) ---

    /// "id duplicado": el id lo asigna el contrato, así que se prueba enviar
    /// exactamente el mismo archivo (mismos parámetros) dos veces.
    function test_RevertWhen_RegisteringSameFileTwice() public {
        vm.startPrank(alice);
        uint256 id = _register(HASH_A, "Mi Tesis", DOI_A, "QmCid");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _register(HASH_A, "Mi Tesis", DOI_A, "QmCid");
        vm.stopPrank();

        assertEq(registry.totalPublications(), 1);
        assertEq(registry.getByHash(HASH_A).id, id);
    }

    function test_RevertWhen_SameHashRegisteredByAnotherAccount() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _registerDefault(HASH_A);
        assertEq(registry.getByHash(HASH_A).registrant, alice);
    }

    // --- register: hash null / vacío ---
    // (hash nulo = bytes32(0) ya cubierto en test_Register_RevertOn_ZeroHash)

    /// Hash "vacío" = SHA-256 de un archivo de 0 bytes. El contrato no lo
    /// distingue de cualquier otro hash y lo acepta.
    function test_Register_HashOfEmptyFile_IsAccepted() public {
        bytes32 emptyFileHash = sha256("");
        vm.prank(alice);
        uint256 id = _registerDefault(emptyFileHash);
        assertEq(registry.getByHash(emptyFileHash).id, id);
    }

    // --- register: títulos repetidos (el contrato no exige títulos únicos) ---

    function test_Register_SameTitle_DifferentHash_Succeeds() public {
        vm.startPrank(alice);
        uint256 id1 = _register(HASH_A, "Mi Tesis", "", "");
        uint256 id2 = _register(HASH_B, "Mi Tesis", "", "");
        vm.stopPrank();
        assertEq(registry.getPublication(id1).title, "Mi Tesis");
        assertEq(registry.getPublication(id2).title, "Mi Tesis");
        assertEq(registry.totalPublications(), 2);
    }

    function test_Register_SameTitleLowercase_Succeeds() public {
        vm.startPrank(alice);
        _register(HASH_A, "Mi Tesis", "", "");
        uint256 id2 = _register(HASH_B, "mi tesis", "", "");
        vm.stopPrank();
        assertEq(registry.getPublication(id2).title, "mi tesis");
        assertEq(registry.totalPublications(), 2);
    }

    function test_Register_SameTitleUppercase_Succeeds() public {
        vm.startPrank(alice);
        _register(HASH_A, "Mi Tesis", "", "");
        uint256 id2 = _register(HASH_B, "MI TESIS", "", "");
        vm.stopPrank();
        assertEq(registry.getPublication(id2).title, "MI TESIS");
        assertEq(registry.totalPublications(), 2);
    }

    // --- register: campos opcionales ---

    function test_Register_WithoutCid_Succeeds() public {
        vm.prank(alice);
        uint256 id = _register(HASH_A, "Sin CID", DOI_A, "");
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.ipfsHash, "");
        assertEq(registry.totalPublications(), 1);
    }

    function test_Register_WithoutDoi_IsNotIndexedByEmptyDoi() public {
        vm.prank(alice);
        uint256 id = _register(HASH_A, "Sin DOI", "", "");
        assertEq(registry.getPublication(id).doi, "");
        assertEq(registry.getByHash(HASH_A).id, id);
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.DoiNotFound.selector, ""));
        registry.getByDoi("");
    }

    // --- register: CID único ---

    string constant CID_A = "bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi";
    string constant CID_B = "bafybeihkoviema7g3gxyt6la7vd5ho32ictqbilu3wnlo3rs7ewhnp7lly";

    // Zero
    function test_Register_ManyWithoutCid_Succeeds() public {
        vm.startPrank(alice);
        _register(HASH_A, "Sin CID 1", "", "");
        _register(HASH_B, "Sin CID 2", "", "");
        vm.stopPrank();
        assertEq(registry.totalPublications(), 2);
    }

    // Many
    function test_Register_DifferentCids_Succeed() public {
        vm.startPrank(alice);
        _register(HASH_A, "Doc A", "", CID_A);
        _register(HASH_B, "Doc B", "", CID_B);
        vm.stopPrank();
        assertEq(registry.getPublication(1).ipfsHash, CID_A);
        assertEq(registry.getPublication(2).ipfsHash, CID_B);
    }

    // Exceptions
    function test_RevertWhen_CidAlreadyRegistered() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", "", CID_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.CidAlreadyRegistered.selector, CID_A)
        );
        _register(HASH_B, "Copia", "", CID_A);
        vm.stopPrank();
    }

    function test_RevertWhen_CidAlreadyRegisteredByAnotherAccount() public {
        vm.prank(alice);
        _register(HASH_A, "Original", "", CID_A);
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.CidAlreadyRegistered.selector, CID_A)
        );
        _register(HASH_B, "Copia", "", CID_A);
        assertEq(registry.getPublication(1).registrant, alice);
    }

    function test_Register_FailedOnDuplicateCid_DoesNotChangeState() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, CID_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.CidAlreadyRegistered.selector, CID_A)
        );
        _register(HASH_B, "Copia", DOI_B, CID_A);
        vm.stopPrank();

        assertEq(registry.totalPublications(), 1);
        _assertNotIndexed(2, HASH_B, DOI_B);
    }

    // Interface: prioridad de errores (hash → DOI → CID)
    function test_Register_DuplicateHashAndCid_RevertsWithHashError() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", "", CID_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _register(HASH_A, "Copia", "", CID_A);
        vm.stopPrank();
    }

    function test_Register_DuplicateDoiAndCid_RevertsWithDoiError() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, CID_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiAlreadyRegistered.selector, DOI_A)
        );
        _register(HASH_B, "Copia", DOI_A, CID_A);
        vm.stopPrank();
    }

    // Boundaries: el contrato compara el CID byte a byte y no lo normaliza
    // (la normalización le corresponde al frontend).
    function test_Register_DoesNotNormalizeCidCase() public {
        vm.startPrank(alice);
        _register(HASH_A, "Minusculas", "", CID_A);
        _register(HASH_B, "Mayusculas", "", "BAFYBEIGDYRZT5SFP7UDM7HU76UH7Y26NF3EFUYLQABF3OCLGTQY55FBZDI");
        vm.stopPrank();
        assertEq(registry.totalPublications(), 2);
    }

    // =========================================================================
    // Propuesta ZOMBIES — 1. register
    // =========================================================================

    // --- register: Zero ---

    function test_Register_OnlyTitleAndHash_Succeeds() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.institution = "";
        vm.prank(alice);
        uint256 id = registry.register(p);

        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.authorNames.length, 0);
        assertEq(pub.authorAddresses.length, 0);
        assertEq(pub.institution, "");
        assertEq(pub.doi, "");
        assertEq(pub.ipfsHash, "");
        assertEq(pub.registrant, alice);
    }

    function test_Register_NoAuthors_StoresEmptyArrays() public {
        vm.prank(alice);
        uint256 id = registry.register(_params(HASH_A));
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.authorNames.length, 0);
        assertEq(pub.authorAddresses.length, 0);
    }

    function test_Register_AuthorWithoutWallet_StoresZeroAddress() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.authorNames = new string[](1);
        p.authorNames[0] = "AUTOR SIN WALLET";
        p.authorAddresses = new address[](1);
        p.authorAddresses[0] = address(0);

        vm.prank(alice);
        uint256 id = registry.register(p);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.authorNames[0], "AUTOR SIN WALLET");
        assertEq(pub.authorAddresses[0], address(0));
    }

    function test_Register_EmptyInstitution_Succeeds() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.institution = "";
        vm.prank(alice);
        uint256 id = registry.register(p);
        assertEq(registry.getPublication(id).institution, "");
    }

    // --- register: One ---

    function test_Register_RegistrantIsSenderNotAuthor() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.authorNames = new string[](1);
        p.authorNames[0] = "BOB";
        p.authorAddresses = new address[](1);
        p.authorAddresses[0] = bob;

        vm.prank(alice);
        uint256 id = registry.register(p);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.registrant, alice);
        assertEq(pub.authorAddresses[0], bob);
    }

    function test_Register_RegistrationDateIsBlockTimestamp() public {
        vm.warp(1_800_000_000);
        vm.prank(alice);
        uint256 id = _registerDefault(HASH_A);
        assertEq(registry.getPublication(id).registrationDate, 1_800_000_000);
    }

    // --- register: Many ---

    function test_Register_ManyAuthors_StoredInOrder() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.authorNames = new string[](3);
        p.authorNames[0] = "ALICE";
        p.authorNames[1] = "SIN WALLET";
        p.authorNames[2] = "BOB";
        p.authorAddresses = new address[](3);
        p.authorAddresses[0] = alice;
        p.authorAddresses[1] = address(0);
        p.authorAddresses[2] = bob;

        vm.prank(alice);
        uint256 id = registry.register(p);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.authorNames.length, 3);
        assertEq(pub.authorAddresses.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(pub.authorNames[i], p.authorNames[i]);
            assertEq(pub.authorAddresses[i], p.authorAddresses[i]);
        }
    }

    function test_Register_NthRegistration_EmitsSingleEventWithIdN() public {
        vm.startPrank(alice);
        _registerDefault(HASH_A);
        _registerDefault(HASH_B);

        vm.recordLogs();
        uint256 id = _registerDefault(keccak256("tercer-doc"));
        vm.stopPrank();

        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(id, 3);
        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(registry));
        assertEq(logs[0].topics[0], AlejandriaRegistry.PublicationRegistered.selector);
        assertEq(logs[0].topics[1], bytes32(uint256(3)));                 // id
        assertEq(logs[0].topics[2], bytes32(uint256(uint160(alice))));    // registrant
        assertEq(logs[0].topics[3], keccak256("tercer-doc"));             // contentHash
    }

    function test_Register_InterleavedAccounts_KeepOwnData() public {
        vm.prank(alice);
        _register(HASH_A, "DE ALICE 1", DOI_A, "");
        vm.prank(bob);
        _register(HASH_B, "DE BOB", DOI_B, "");
        vm.prank(alice);
        _register(keccak256("tercer-doc"), "DE ALICE 2", "", "");

        assertEq(registry.getPublication(1).registrant, alice);
        assertEq(registry.getPublication(1).title, "DE ALICE 1");
        assertEq(registry.getPublication(2).registrant, bob);
        assertEq(registry.getPublication(2).title, "DE BOB");
        assertEq(registry.getPublication(3).registrant, alice);
        assertEq(registry.getPublication(3).title, "DE ALICE 2");
    }

    // --- register: Boundaries ---

    function test_Register_FirstAndLastPubType() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.pubType = AlejandriaRegistry.PublicationType.THESIS;
        vm.expectEmit(true, true, true, true);
        emit AlejandriaRegistry.PublicationRegistered(
            1, alice, HASH_A, AlejandriaRegistry.PublicationType.THESIS
        );
        vm.prank(alice);
        registry.register(p);

        p = _params(HASH_B);
        p.pubType = AlejandriaRegistry.PublicationType.OTHER;
        vm.expectEmit(true, true, true, true);
        emit AlejandriaRegistry.PublicationRegistered(
            2, alice, HASH_B, AlejandriaRegistry.PublicationType.OTHER
        );
        vm.prank(alice);
        registry.register(p);

        assertEq(uint8(registry.getPublication(1).pubType), 0);
        assertEq(uint8(registry.getPublication(2).pubType), 6);
    }

    /// Copia de RegisterParams con pubType como uint8, para poder codificar
    /// un valor fuera del rango del enum (no se puede con el tipo real).
    struct RawRegisterParams {
        string title;
        string[] authorNames;
        address[] authorAddresses;
        uint8 pubType;
        bytes32 contentHash;
        string institution;
        string doi;
        string ipfsHash;
    }

    function test_RevertWhen_PubTypeOutOfRange() public {
        RawRegisterParams memory raw = RawRegisterParams({
            title: "Titulo", authorNames: emptyNames, authorAddresses: emptyAddrs,
            pubType: 7, contentHash: HASH_A, institution: "", doi: "", ipfsHash: ""
        });
        vm.prank(alice);
        (bool ok, ) = address(registry).call(
            abi.encodeWithSelector(AlejandriaRegistry.register.selector, raw)
        );
        assertFalse(ok);
        assertEq(registry.totalPublications(), 0);

        raw.pubType = 6; // control: el último valor válido sí pasa
        vm.prank(alice);
        (ok, ) = address(registry).call(
            abi.encodeWithSelector(AlejandriaRegistry.register.selector, raw)
        );
        assertTrue(ok);
        assertEq(registry.totalPublications(), 1);
    }

    function test_Register_MinAndMaxNonZeroHash_Accepted() public {
        bytes32 minHash = bytes32(uint256(1));
        bytes32 maxHash = bytes32(type(uint256).max);
        vm.startPrank(alice);
        _registerDefault(minHash);
        _registerDefault(maxHash);
        vm.stopPrank();
        assertEq(registry.getByHash(minHash).id, 1);
        assertEq(registry.getByHash(maxHash).id, 2);
    }

    function test_Register_SingleByteTitle_Succeeds() public {
        vm.prank(alice);
        uint256 id = _register(HASH_A, "A", "", "");
        assertEq(registry.getPublication(id).title, "A");
    }

    /// El contrato solo rechaza el título vacío; validar espacios le corresponde al frontend.
    function test_Register_WhitespaceTitle_IsAccepted() public {
        vm.prank(alice);
        uint256 id = _register(HASH_A, " ", "", "");
        assertEq(registry.getPublication(id).title, " ");
    }

    function test_Register_LongStrings_RoundTrip() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.title = _repeat("t", 2048);
        p.institution = _repeat("i", 2048);
        p.doi = _repeat("d", 2048);
        p.ipfsHash = _repeat("c", 2048);

        vm.prank(alice);
        uint256 id = registry.register(p);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.title, p.title);
        assertEq(pub.institution, p.institution);
        assertEq(pub.doi, p.doi);
        assertEq(pub.ipfsHash, p.ipfsHash);
        assertEq(registry.getByDoi(p.doi).id, id);
    }

    function test_Register_Unicode_RoundTrip() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.title = unicode"Teoría de la información: niño, 量子, 📚";
        p.institution = unicode"Universidad Autónoma — Ñuñoa";
        p.authorNames = new string[](1);
        p.authorNames[0] = unicode"José Ñúñez 李";
        p.authorAddresses = new address[](1);

        vm.prank(alice);
        uint256 id = registry.register(p);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.title, p.title);
        assertEq(pub.institution, p.institution);
        assertEq(pub.authorNames[0], p.authorNames[0]);
    }

    function testFuzz_Register_AnyNonZeroHash(bytes32 h) public {
        vm.assume(h != bytes32(0));
        vm.prank(alice);
        _registerDefault(h);
        assertEq(registry.getByHash(h).id, 1);
    }

    function testFuzz_Register_RoundTripStrings(
        string memory title,
        string memory doi,
        string memory cid
    ) public {
        vm.assume(bytes(title).length > 0);
        vm.prank(alice);
        uint256 id = _register(HASH_A, title, doi, cid);
        AlejandriaRegistry.Publication memory pub = registry.getPublication(id);
        assertEq(pub.title, title);
        assertEq(pub.doi, doi);
        assertEq(pub.ipfsHash, cid);
    }

    // --- register: Interface (prioridad de errores) ---

    function test_Register_DuplicateHashAndDoi_RevertsWithHashError() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _register(HASH_A, "Copia", DOI_A, "");
        vm.stopPrank();
    }

    function test_Register_EmptyTitleAndZeroHash_RevertsWithEmptyTitle() public {
        vm.prank(alice);
        vm.expectRevert(AlejandriaRegistry.EmptyTitle.selector);
        _register(bytes32(0), "", "", "");
    }

    function test_Register_ZeroHashAndDuplicateDoi_RevertsWithInvalidHash() public {
        vm.startPrank(alice);
        _register(HASH_A, "Original", DOI_A, "");
        vm.expectRevert(AlejandriaRegistry.InvalidContentHash.selector);
        _register(bytes32(0), "Copia", DOI_A, "");
        vm.stopPrank();
    }

    // --- register: Exceptions ---

    function test_RevertWhen_DoiAlreadyRegisteredByAnotherAccount() public {
        vm.prank(alice);
        _register(HASH_A, "Original", DOI_A, "");
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiAlreadyRegistered.selector, DOI_A)
        );
        _register(HASH_B, "Copia", DOI_A, "");
        assertEq(registry.getByDoi(DOI_A).contentHash, HASH_A);
        assertEq(registry.getByDoi(DOI_A).registrant, alice);
    }

    /// Flujo del frontend: ambos revisan con getByHash antes de registrar.
    function test_RevertWhen_TwoAccountsCheckThenRegisterSameHash() public {
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, HASH_A));
        registry.getByHash(HASH_A);
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, HASH_A));
        registry.getByHash(HASH_A);

        vm.prank(alice);
        _registerDefault(HASH_A);
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.ContentHashAlreadyRegistered.selector, HASH_A)
        );
        _registerDefault(HASH_A);
        assertEq(registry.getByHash(HASH_A).registrant, alice);
    }

    // --- register: identificadores externos (el contrato no normaliza) ---

    function test_Register_DoesNotNormalizeDoiCase() public {
        vm.startPrank(alice);
        _register(HASH_A, "Mayusculas", "10.1234/ABC", "");
        _register(HASH_B, "Minusculas", "10.1234/abc", "");
        vm.stopPrank();
        assertEq(registry.getByDoi("10.1234/ABC").id, 1);
        assertEq(registry.getByDoi("10.1234/abc").id, 2);
    }

    function test_Register_DoiUrlAndPlainForm_AreDistinct() public {
        vm.startPrank(alice);
        _register(HASH_A, "URL", "https://doi.org/10.1234/x", "");
        _register(HASH_B, "Simple", "10.1234/x", "");
        vm.stopPrank();
        assertEq(registry.getByDoi("https://doi.org/10.1234/x").id, 1);
        assertEq(registry.getByDoi("10.1234/x").id, 2);
    }

    function test_Register_DoesNotTrimDoi() public {
        vm.startPrank(alice);
        _register(HASH_A, "Con espacios", " 10.1234/x ", "");
        _register(HASH_B, "Sin espacios", "10.1234/x", "");
        vm.stopPrank();
        assertEq(registry.getByDoi(" 10.1234/x ").id, 1);
        assertEq(registry.getByDoi("10.1234/x").id, 2);
    }

    function test_Register_WhitespaceDoi_IsIndexed() public {
        vm.startPrank(alice);
        _register(HASH_A, "Doi espacio", " ", "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiAlreadyRegistered.selector, " ")
        );
        _register(HASH_B, "Doi espacio 2", " ", "");
        vm.stopPrank();
        assertEq(registry.getByDoi(" ").id, 1);
    }

    function test_Register_UnicodeNfcAndNfdDoi_AreDistinct() public {
        // "í" en NFC = U+00ED (c3 ad); en NFD = "i" + U+0301 (cc 81)
        string memory nfc = string(abi.encodePacked("10.1234/teor", hex"c3ad", "a"));
        string memory nfd = string(abi.encodePacked("10.1234/teori", hex"cc81", "a"));

        vm.prank(alice);
        _register(HASH_A, "NFC", nfc, "");
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.DoiNotFound.selector, nfd));
        registry.getByDoi(nfd);

        vm.prank(alice);
        _register(HASH_B, "NFD", nfd, "");
        assertEq(registry.getByDoi(nfc).id, 1);
        assertEq(registry.getByDoi(nfd).id, 2);
    }

    // =========================================================================
    // Propuesta ZOMBIES — 2. Búsquedas
    // =========================================================================

    // --- búsquedas: Zero ---

    function test_GetByHash_ZeroHash_NeverIndexed() public {
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, bytes32(0)));
        registry.getByHash(bytes32(0));

        vm.prank(alice);
        _registerDefault(HASH_A);

        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, bytes32(0)));
        registry.getByHash(bytes32(0));
    }

    // --- búsquedas: Boundaries ---

    function test_GetPublication_RevertWhen_IdIsUintMax() public {
        vm.prank(alice);
        _registerDefault(HASH_A);
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, type(uint256).max)
        );
        registry.getPublication(type(uint256).max);
    }

    function test_Search_FirstAndLastOfThree_ByIdHashAndDoi() public {
        bytes32 hashC = keccak256("tercer-doc");
        string memory doiC = "10.0000/test-c";
        vm.startPrank(alice);
        _register(HASH_A, "PRIMERO", DOI_A, "");
        _register(HASH_B, "SEGUNDO", DOI_B, "");
        _register(hashC, "TERCERO", doiC, "");
        vm.stopPrank();

        assertEq(registry.getPublication(1).title, "PRIMERO");
        assertEq(registry.getByHash(HASH_A).title, "PRIMERO");
        assertEq(registry.getByDoi(DOI_A).title, "PRIMERO");

        assertEq(registry.getPublication(3).title, "TERCERO");
        assertEq(registry.getByHash(hashC).title, "TERCERO");
        assertEq(registry.getByDoi(doiC).title, "TERCERO");
    }

    /// El frontend colapsa espacios al registrar, pero no al buscar.
    function test_GetByDoi_DifferentInternalWhitespace_NotFound() public {
        vm.prank(alice);
        _register(HASH_A, "Espacios", "10.1234/a b", "");
        vm.expectRevert(
            abi.encodeWithSelector(AlejandriaRegistry.DoiNotFound.selector, "10.1234/a  b")
        );
        registry.getByDoi("10.1234/a  b");
        assertEq(registry.getByDoi("10.1234/a b").id, 1);
    }

    // --- búsquedas: Interface ---

    function test_Search_AllLookupsReturnSameStruct() public {
        AlejandriaRegistry.RegisterParams memory p = _params(HASH_A);
        p.title = "MISMO STRUCT";
        p.doi = DOI_A;
        p.ipfsHash = "QmCid";
        p.pubType = AlejandriaRegistry.PublicationType.BOOK;
        p.authorNames = new string[](2);
        p.authorNames[0] = "ALICE";
        p.authorNames[1] = "SIN WALLET";
        p.authorAddresses = new address[](2);
        p.authorAddresses[0] = alice;
        p.authorAddresses[1] = address(0);
        vm.prank(alice);
        uint256 id = registry.register(p);

        AlejandriaRegistry.Publication memory byId = registry.getPublication(id);
        _assertSamePublication(byId, registry.getByHash(HASH_A));
        _assertSamePublication(byId, registry.getByDoi(DOI_A));
    }

    function test_Search_DoesNotWriteState() public {
        vm.prank(alice);
        _register(HASH_A, "Titulo", DOI_A, "");

        vm.record();
        registry.getPublication(1);
        registry.getByHash(HASH_A);
        registry.getByDoi(DOI_A);
        registry.totalPublications();
        (, bytes32[] memory writes) = vm.accesses(address(registry));

        assertEq(writes.length, 0);
        assertEq(registry.totalPublications(), 1);
    }

    // --- helpers ---

    function _assertSamePublication(
        AlejandriaRegistry.Publication memory a,
        AlejandriaRegistry.Publication memory b
    ) internal pure {
        assertEq(a.id, b.id);
        assertEq(a.title, b.title);
        assertEq(uint8(a.pubType), uint8(b.pubType));
        assertEq(a.registrationDate, b.registrationDate);
        assertEq(a.contentHash, b.contentHash);
        assertEq(a.institution, b.institution);
        assertEq(a.doi, b.doi);
        assertEq(a.ipfsHash, b.ipfsHash);
        assertEq(a.registrant, b.registrant);
        assertEq(a.isActive, b.isActive);
        assertEq(a.authorNames.length, b.authorNames.length);
        for (uint256 i = 0; i < a.authorNames.length; i++) {
            assertEq(a.authorNames[i], b.authorNames[i]);
        }
        assertEq(a.authorAddresses, b.authorAddresses);
    }

    function _params(bytes32 hash) internal view returns (AlejandriaRegistry.RegisterParams memory) {
        return AlejandriaRegistry.RegisterParams({
            title:           "Publicacion de prueba",
            authorNames:     emptyNames,
            authorAddresses: emptyAddrs,
            pubType:         AlejandriaRegistry.PublicationType.OTHER,
            contentHash:     hash,
            institution:     "Universidad de prueba",
            doi:             "",
            ipfsHash:        ""
        });
    }

    function _repeat(string memory ch, uint256 n) internal pure returns (string memory) {
        bytes memory out = new bytes(n);
        bytes1 c = bytes(ch)[0];
        for (uint256 i = 0; i < n; i++) out[i] = c;
        return string(out);
    }

    function _register(bytes32 hash, string memory title, string memory doi, string memory cid)
        internal returns (uint256)
    {
        return registry.register(
            AlejandriaRegistry.RegisterParams({
                title:           title,
                authorNames:     emptyNames,
                authorAddresses: emptyAddrs,
                pubType:         AlejandriaRegistry.PublicationType.OTHER,
                contentHash:     hash,
                institution:     "Universidad de prueba",
                doi:             doi,
                ipfsHash:        cid
            })
        );
    }

    /// Comprueba que el id, hash y DOI dados no están indexados.
    /// Un hash bytes32(0) o un DOI vacío se omiten.
    function _assertNotIndexed(uint256 id, bytes32 hash, string memory doi) internal {
        vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.PublicationNotFound.selector, id));
        registry.getPublication(id);
        if (hash != bytes32(0)) {
            vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.HashNotFound.selector, hash));
            registry.getByHash(hash);
        }
        if (bytes(doi).length > 0) {
            vm.expectRevert(abi.encodeWithSelector(AlejandriaRegistry.DoiNotFound.selector, doi));
            registry.getByDoi(doi);
        }
    }

    function _registerDefault(bytes32 hash) internal returns (uint256) {
        return registry.register(
            AlejandriaRegistry.RegisterParams({
                title:           "Publicacion de prueba",
                authorNames:     emptyNames,
                authorAddresses: emptyAddrs,
                pubType:         AlejandriaRegistry.PublicationType.OTHER,
                contentHash:     hash,
                institution:     "Universidad de prueba",
                doi:             "",   // vacío para no generar conflictos de DOI
                ipfsHash:        ""
            })
        );
    }
}
