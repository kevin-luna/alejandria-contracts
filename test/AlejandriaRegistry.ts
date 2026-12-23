import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { network } from "hardhat";
import { keccak256, sha256, toBytes, zeroAddress, zeroHash } from "viem";

const HASH_A = keccak256(toBytes("documento-tesis-alice"));
const HASH_B = keccak256(toBytes("documento-articulo-bob"));
const HASH_C = keccak256(toBytes("tercer-doc"));

const DOI_A = "10.1234/test-a";
const DOI_B = "10.5678/test-b";
const DOI_C = "10.0000/test-c";

const PublicationType = {
  THESIS:      0,
  TESINA:      1,
  ARTICLE:     2,
  JOURNAL:     3,
  PROCEEDINGS: 4,
  BOOK:        5,
  OTHER:       6,
} as const;

type PubType = (typeof PublicationType)[keyof typeof PublicationType];

describe("AlejandriaRegistry", async function () {
  const { viem } = await network.create();
  const [admin, alice, bob, charlie] = await viem.getWalletClients();

  async function deployRegistry() {
    return viem.deployContract("AlejandriaRegistry");
  }

  function makeRegisterParams(
    hash = HASH_A,
    pubType: PubType = PublicationType.OTHER,
    overrides: Partial<{
      title: string;
      authorNames: string[];
      authorAddresses: `0x${string}`[];
      institution: string;
      doi: string;
      ipfsHash: string;
    }> = {},
  ) {
    return {
      title:           "Publicacion de prueba",
      authorNames:     [] as string[],
      authorAddresses: [] as `0x${string}`[],
      pubType,
      contentHash:     hash,
      institution:     "Universidad de prueba",
      doi:             "",        // vacío por defecto; el DOI es opcional
      ipfsHash:        "",
      ...overrides,
    } as const;
  }

  function registerDefault(
    registry: Awaited<ReturnType<typeof deployRegistry>>,
    hash = HASH_A,
    sender = alice,
    pubType: PubType = PublicationType.OTHER,
  ) {
    return registry.write.register([makeRegisterParams(hash, pubType)], {
      account: sender.account,
    });
  }

  // --- register ---

  it("register: asigna IDs secuenciales", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await registerDefault(registry, HASH_B);
    assert.equal(await registry.read.totalPublications(), 2n);
  });

  it("register: almacena metadatos correctamente", async () => {
    const registry = await deployRegistry();
    await registry.write.register(
      [
        makeRegisterParams(HASH_A, PublicationType.THESIS, {
          title:           "Mi Tesis",
          authorNames:     ["Alice"],
          authorAddresses: [alice.account.address],
          institution:     "UNAM",
          doi:             "10.1234/test",
          ipfsHash:        "QmHash123",
        }),
      ],
      { account: alice.account },
    );

    const pub = await registry.read.getPublication([1n]);
    assert.equal(pub.title, "Mi Tesis");
    assert.equal(pub.pubType, PublicationType.THESIS);
    assert.equal(pub.contentHash, HASH_A);
    assert.equal(pub.institution, "UNAM");
    assert.equal(pub.doi, "10.1234/test");
    assert.equal(pub.ipfsHash, "QmHash123");
    assert.equal(pub.registrant.toLowerCase(), alice.account.address.toLowerCase());
    assert.equal(pub.isActive, true);
  });

  it("register: emite evento PublicationRegistered", async () => {
    const registry = await deployRegistry();
    const publicClient = await viem.getPublicClient();
    const blockBefore = await publicClient.getBlockNumber();

    await registerDefault(registry, HASH_A, alice, PublicationType.ARTICLE);

    const events = await publicClient.getContractEvents({
      address: registry.address,
      abi: registry.abi,
      eventName: "PublicationRegistered",
      fromBlock: blockBefore,
      strict: true,
    });

    assert.equal(events.length, 1);
    assert.equal(events[0].args.id, 1n);
    assert.equal(events[0].args.contentHash, HASH_A);
    assert.equal(events[0].args.pubType, PublicationType.ARTICLE);
  });

  it("register: revierte con título vacío", async () => {
    const registry = await deployRegistry();
    await assert.rejects(
      registry.write.register(
        [makeRegisterParams(HASH_A, PublicationType.OTHER, { title: "" })],
        { account: alice.account },
      ),
      /EmptyTitle/,
    );
  });

  it("register: revierte con hash cero", async () => {
    const registry = await deployRegistry();
    await assert.rejects(
      registry.write.register(
        [{ ...makeRegisterParams(), contentHash: zeroHash }],
        { account: alice.account },
      ),
      /InvalidContentHash/,
    );
  });

  it("register: rechaza un hash con formato inválido y no altera el contador", async () => {
    const registry = await deployRegistry();
    const invalidHashes = [
      "0x1234",                     // demasiado corto
      `${HASH_A}ff`,                // demasiado largo
      "0x" + "zz".repeat(32),       // no hexadecimal
      "",                           // vacío
    ] as `0x${string}`[];

    for (const contentHash of invalidHashes) {
      await assert.rejects(
        registry.write.register(
          [{ ...makeRegisterParams(), contentHash }],
          { account: alice.account },
        ),
        `se esperaba rechazo para contentHash=${JSON.stringify(contentHash)}`,
      );
    }
    assert.equal(await registry.read.totalPublications(), 0n);
  });

  it("register: revierte con hash duplicado", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await assert.rejects(registerDefault(registry, HASH_A), /ContentHashAlreadyRegistered/);
  });

  it("register: revierte con DOI duplicado", async () => {
    const registry = await deployRegistry();
    await registry.write.register(
      [makeRegisterParams(HASH_A, PublicationType.OTHER, { doi: "10.9999/dup" })],
      { account: alice.account },
    );
    await assert.rejects(
      registry.write.register(
        [makeRegisterParams(HASH_B, PublicationType.OTHER, { doi: "10.9999/dup" })],
        { account: alice.account },
      ),
      /DoiAlreadyRegistered/,
    );
  });

  it("register: permite registrar sin DOI", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);   // doi = ""
    await registerDefault(registry, HASH_B);   // doi = "" de nuevo, no debe fallar
    assert.equal(await registry.read.totalPublications(), 2n);
  });

  // --- getByHash ---

  it("getByHash: devuelve la publicación por hash de contenido", async () => {
    const registry = await deployRegistry();
    await registry.write.register(
      [makeRegisterParams(HASH_A, PublicationType.THESIS, { title: "Tesis Hash" })],
      { account: alice.account },
    );
    const pub = await registry.read.getByHash([HASH_A]);
    assert.equal(pub.title, "Tesis Hash");
    assert.equal(pub.contentHash, HASH_A);
    assert.equal(pub.pubType, PublicationType.THESIS);
  });

  it("getByHash: revierte con HashNotFound para hash desconocido", async () => {
    const registry = await deployRegistry();
    await assert.rejects(
      registry.read.getByHash([HASH_B]),
      /HashNotFound/,
    );
  });

  it("getByHash: devuelve datos aunque la publicación esté revocada", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await registry.write.revoke([1n], { account: alice.account });
    const pub = await registry.read.getByHash([HASH_A]);
    assert.equal(pub.isActive, false);
    assert.equal(pub.contentHash, HASH_A);
  });

  // --- getByDoi ---

  it("getByDoi: devuelve la publicación por DOI", async () => {
    const registry = await deployRegistry();
    await registry.write.register(
      [makeRegisterParams(HASH_A, PublicationType.ARTICLE, {
        title: "Artículo DOI",
        doi:   "10.5678/articulo-doi",
      })],
      { account: alice.account },
    );
    const pub = await registry.read.getByDoi(["10.5678/articulo-doi"]);
    assert.equal(pub.title, "Artículo DOI");
    assert.equal(pub.doi, "10.5678/articulo-doi");
    assert.equal(pub.pubType, PublicationType.ARTICLE);
  });

  it("getByDoi: revierte con DoiNotFound para DOI desconocido", async () => {
    const registry = await deployRegistry();
    await assert.rejects(
      registry.read.getByDoi(["10.0000/no-existe"]),
      /DoiNotFound/,
    );
  });

  it("getByDoi: devuelve datos aunque la publicación esté revocada", async () => {
    const registry = await deployRegistry();
    await registry.write.register(
      [makeRegisterParams(HASH_A, PublicationType.OTHER, { doi: "10.0001/revocada" })],
      { account: alice.account },
    );
    await registry.write.revoke([1n], { account: alice.account });
    const pub = await registry.read.getByDoi(["10.0001/revocada"]);
    assert.equal(pub.isActive, false);
    assert.equal(pub.doi, "10.0001/revocada");
  });

  // --- revoke ---

  it("revoke: desactiva la publicación", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await registry.write.revoke([1n], { account: alice.account });
    const pub = await registry.read.getPublication([1n]);
    assert.equal(pub.isActive, false);
  });

  it("revoke: revierte si ya está revocada", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await registry.write.revoke([1n], { account: alice.account });
    await assert.rejects(
      registry.write.revoke([1n], { account: alice.account }),
      /PublicationInactive/,
    );
  });

  // --- transferRegistration ---

  it("transferRegistration: cambia el propietario", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await registry.write.transferRegistration([1n, bob.account.address], { account: alice.account });
    const pub = await registry.read.getPublication([1n]);
    assert.equal(pub.registrant.toLowerCase(), bob.account.address.toLowerCase());
  });

  it("transferRegistration: revierte con dirección cero", async () => {
    const registry = await deployRegistry();
    await registerDefault(registry, HASH_A);
    await assert.rejects(
      registry.write.transferRegistration([1n, zeroAddress], { account: alice.account }),
      /ZeroAddress/,
    );
  });

  // --- transferAdmin ---

  it("transferAdmin: cambia el administrador", async () => {
    const registry = await deployRegistry();
    await registry.write.transferAdmin([bob.account.address], { account: admin.account });
    const newAdmin = await registry.read.admin();
    assert.equal(newAdmin.toLowerCase(), bob.account.address.toLowerCase());
  });

  it("transferAdmin: revierte si no es admin", async () => {
    const registry = await deployRegistry();
    await assert.rejects(
      registry.write.transferAdmin([alice.account.address], { account: alice.account }),
      /NotAuthorized/,
    );
  });

  // --- getPublication errors ---

  it("getPublication: revierte con ID inexistente", async () => {
    const registry = await deployRegistry();
    await assert.rejects(registry.read.getPublication([99n]), /PublicationNotFound/);
  });

  describe("ZOMBIES", () => {
    type Registry = Awaited<ReturnType<typeof deployRegistry>>;

    function register(
      registry: Registry,
      hash: `0x${string}`,
      opts: { title?: string; doi?: string; ipfsHash?: string } = {},
      sender = alice,
    ) {
      return registry.write.register(
        [makeRegisterParams(hash, PublicationType.OTHER, opts)],
        { account: sender.account },
      );
    }

    const sameAddress = (a: string, b: string) => assert.equal(a.toLowerCase(), b.toLowerCase());

    /// _publications, _hashToId y _doiToId son privados: se verifica que no
    /// crecieron comprobando que el id, el hash y el DOI siguen sin encontrarse.
    async function assertNotIndexed(
      registry: Registry,
      id: bigint,
      hash?: `0x${string}`,
      doi?: string,
    ) {
      await assert.rejects(registry.read.getPublication([id]), /PublicationNotFound/);
      if (hash) await assert.rejects(registry.read.getByHash([hash]), /HashNotFound/);
      if (doi) await assert.rejects(registry.read.getByDoi([doi]), /DoiNotFound/);
    }

    describe("Zero", () => {
      it("con 0 registros totalPublications retorna 0", async () => {
        const registry = await deployRegistry();
        assert.equal(await registry.read.totalPublications(), 0n);
      });

      it("con 0 registros getPublication(1) revierte con PublicationNotFound", async () => {
        const registry = await deployRegistry();
        await assert.rejects(registry.read.getPublication([1n]), /PublicationNotFound/);
      });
    });

    describe("One", () => {
      it("un registro exitoso incrementa el contador", async () => {
        const registry = await deployRegistry();
        assert.equal(await registry.read.totalPublications(), 0n);
        await register(registry, HASH_A);
        assert.equal(await registry.read.totalPublications(), 1n);
      });

      it("con 1 registro totalPublications retorna 1", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);
        assert.equal(await registry.read.totalPublications(), 1n);
      });

      it("buscar por un id existente devuelve un objeto de registro", async () => {
        const registry = await deployRegistry();
        const publicClient = await viem.getPublicClient();
        await register(registry, HASH_A, { title: "Tesis por id", doi: DOI_A, ipfsHash: "QmCid" });
        const block = await publicClient.getBlock();

        const pub = await registry.read.getPublication([1n]);
        assert.equal(pub.id, 1n);
        assert.equal(pub.title, "Tesis por id");
        assert.equal(pub.contentHash, HASH_A);
        assert.equal(pub.doi, DOI_A);
        assert.equal(pub.ipfsHash, "QmCid");
        sameAddress(pub.registrant, alice.account.address);
        assert.equal(pub.registrationDate, block.timestamp);
        assert.equal(pub.isActive, true);
      });

      it("buscar por un hash existente devuelve un objeto de registro", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Por hash" });
        const pub = await registry.read.getByHash([HASH_A]);
        assert.equal(pub.id, 1n);
        assert.equal(pub.title, "Por hash");
        assert.equal(pub.contentHash, HASH_A);
      });

      it("buscar por un doi existente devuelve un objeto de registro", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Por DOI", doi: DOI_A });
        const pub = await registry.read.getByDoi([DOI_A]);
        assert.equal(pub.id, 1n);
        assert.equal(pub.title, "Por DOI");
        assert.equal(pub.doi, DOI_A);
      });

      it("registro exitoso emite evento PublicationRegistered", async () => {
        const registry = await deployRegistry();
        const publicClient = await viem.getPublicClient();
        const blockBefore = await publicClient.getBlockNumber();

        await registerDefault(registry, HASH_A, bob, PublicationType.BOOK);

        const events = await publicClient.getContractEvents({
          address: registry.address,
          abi: registry.abi,
          eventName: "PublicationRegistered",
          fromBlock: blockBefore,
          strict: true,
        });
        assert.equal(events.length, 1);
        assert.equal(events[0].args.id, 1n);
        sameAddress(events[0].args.registrant, bob.account.address);
        assert.equal(events[0].args.contentHash, HASH_A);
        assert.equal(events[0].args.pubType, PublicationType.BOOK);
      });
    });

    describe("Many", () => {
      it("con 3 registros totalPublications retorna 3", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, {}, alice);
        await register(registry, HASH_B, {}, bob);
        await register(registry, HASH_C, {}, alice);
        assert.equal(await registry.read.totalPublications(), 3n);
      });

      it("varios registros: cada uno se encuentra por id, hash y DOI", async () => {
        const registry = await deployRegistry();
        const entries = [
          { hash: HASH_A, doi: DOI_A, sender: alice },
          { hash: HASH_B, doi: DOI_B, sender: bob },
          { hash: HASH_C, doi: DOI_C, sender: alice },
        ];
        for (const e of entries) await register(registry, e.hash, { doi: e.doi }, e.sender);

        for (const [i, e] of entries.entries()) {
          const id = BigInt(i + 1);
          const pub = await registry.read.getPublication([id]);
          assert.equal(pub.contentHash, e.hash);
          sameAddress(pub.registrant, e.sender.account.address);
          assert.equal((await registry.read.getByHash([e.hash])).id, id);
          assert.equal((await registry.read.getByDoi([e.doi])).id, id);
        }
      });
    });

    describe("Boundaries", () => {
      it("buscar el id 0 revierte con PublicationNotFound", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);
        await assert.rejects(registry.read.getPublication([0n]), /PublicationNotFound/);
      });

      it("buscar el id count+1 revierte; el id count es válido", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);
        assert.equal((await registry.read.getPublication([1n])).id, 1n);
        await assert.rejects(registry.read.getPublication([2n]), /PublicationNotFound/);
      });
    });

    describe("Exceptions", () => {
      it("buscar por un id inexistente revierte con PublicationNotFound", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);
        await assert.rejects(registry.read.getPublication([42n]), /PublicationNotFound/);
      });

      it("buscar por un hash inexistente lanza HashNotFound(contentHash)", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);
        await assert.rejects(
          registry.read.getByHash([HASH_B]),
          (err: Error) => /HashNotFound/.test(err.message) && err.message.includes(HASH_B),
        );
      });

      it("buscar por un doi inexistente lanza DoiNotFound(doi)", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { doi: DOI_A });
        await assert.rejects(
          registry.read.getByDoi([DOI_B]),
          (err: Error) => /DoiNotFound/.test(err.message) && err.message.includes(DOI_B),
        );
      });

      it("si falla un registro el contador no se afecta", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A);

        await assert.rejects(register(registry, HASH_B, { title: "" }), /EmptyTitle/);
        await assert.rejects(register(registry, zeroHash), /InvalidContentHash/);
        await assert.rejects(register(registry, HASH_A), /ContentHashAlreadyRegistered/);

        assert.equal(await registry.read.totalPublications(), 1n);
      });

      it("si falla un registro (título vacío) no crecen _publications, _hashToId, _doiToId", async () => {
        const registry = await deployRegistry();
        await assert.rejects(register(registry, HASH_B, { title: "", doi: DOI_B }), /EmptyTitle/);
        await assertNotIndexed(registry, 1n, HASH_B, DOI_B);
      });

      it("si falla un registro (hash duplicado) no crecen _publications, _doiToId", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Original", doi: DOI_A });
        await assert.rejects(
          register(registry, HASH_A, { title: "Copia", doi: DOI_B }),
          /ContentHashAlreadyRegistered/,
        );
        await assertNotIndexed(registry, 2n, undefined, DOI_B);
        assert.equal((await registry.read.getByHash([HASH_A])).title, "Original");
      });

      it("si falla un registro (DOI duplicado) no crecen _publications, _hashToId", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Original", doi: DOI_A });
        await assert.rejects(
          register(registry, HASH_B, { title: "Copia", doi: DOI_A }),
          /DoiAlreadyRegistered/,
        );
        await assertNotIndexed(registry, 2n, HASH_B);
        assert.equal((await registry.read.getByDoi([DOI_A])).contentHash, HASH_A);
      });

      // "id duplicado": el id lo asigna el contrato, así que se envía
      // exactamente el mismo archivo (mismos parámetros) dos veces.
      it("registrar un archivo ya existente (id duplicado) revierte", async () => {
        const registry = await deployRegistry();
        const opts = { title: "Mi Tesis", doi: DOI_A, ipfsHash: "QmCid" };
        await register(registry, HASH_A, opts);
        await assert.rejects(register(registry, HASH_A, opts), /ContentHashAlreadyRegistered/);
        assert.equal(await registry.read.totalPublications(), 1n);
        assert.equal((await registry.read.getByHash([HASH_A])).id, 1n);
      });

      it("registrar un archivo ya existente (hash duplicado) desde otra cuenta revierte", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, {}, alice);
        await assert.rejects(register(registry, HASH_A, {}, bob), /ContentHashAlreadyRegistered/);
        sameAddress((await registry.read.getByHash([HASH_A])).registrant, alice.account.address);
      });

      it("registrar archivo con hash null revierte con InvalidContentHash", async () => {
        const registry = await deployRegistry();
        await assert.rejects(register(registry, zeroHash), /InvalidContentHash/);
        assert.equal(await registry.read.totalPublications(), 0n);
      });

      // Hash "vacío" = SHA-256 de un archivo de 0 bytes: el contrato lo acepta.
      it("registrar archivo con hash vacío (sha256 de 0 bytes) se acepta", async () => {
        const registry = await deployRegistry();
        const emptyFileHash = sha256(toBytes(""));
        await register(registry, emptyFileHash);
        assert.equal((await registry.read.getByHash([emptyFileHash])).id, 1n);
      });

      // El hash con formato inválido ya está cubierto arriba en
      // "register: rechaza un hash con formato inválido y no altera el contador".
    });

    describe("Scenarios", () => {
      it("registrar un archivo con el mismo nombre (otro hash) pasa", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Mi Tesis" });
        await register(registry, HASH_B, { title: "Mi Tesis" });
        assert.equal((await registry.read.getPublication([1n])).title, "Mi Tesis");
        assert.equal((await registry.read.getPublication([2n])).title, "Mi Tesis");
        assert.equal(await registry.read.totalPublications(), 2n);
      });

      it("registrar un archivo con el mismo nombre (en minúsculas) pasa", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Mi Tesis" });
        await register(registry, HASH_B, { title: "mi tesis" });
        assert.equal((await registry.read.getPublication([2n])).title, "mi tesis");
        assert.equal(await registry.read.totalPublications(), 2n);
      });

      it("registrar un archivo con el mismo nombre (en mayúsculas) pasa", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Mi Tesis" });
        await register(registry, HASH_B, { title: "MI TESIS" });
        assert.equal((await registry.read.getPublication([2n])).title, "MI TESIS");
        assert.equal(await registry.read.totalPublications(), 2n);
      });

      it("registra un archivo sin CID", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Sin CID", doi: DOI_A, ipfsHash: "" });
        assert.equal((await registry.read.getPublication([1n])).ipfsHash, "");
        assert.equal(await registry.read.totalPublications(), 1n);
      });

      it("registro sin doi pasa y el DOI vacío no queda indexado", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { title: "Sin DOI", doi: "" });
        assert.equal((await registry.read.getPublication([1n])).doi, "");
        assert.equal((await registry.read.getByHash([HASH_A])).id, 1n);
        await assert.rejects(registry.read.getByDoi([""]), /DoiNotFound/);
      });
    });
  });
  // ===========================================================================
  // CID único: un archivo de IPFS no puede asociarse a varios registros
  // ===========================================================================

  describe("CID único", () => {
    const CID_A = "bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi";
    const CID_B = "bafybeihkoviema7g3gxyt6la7vd5ho32ictqbilu3wnlo3rs7ewhnp7lly";

    function register(
      registry: Awaited<ReturnType<typeof deployRegistry>>,
      hash: `0x${string}`,
      opts: { title?: string; doi?: string; ipfsHash?: string } = {},
      sender = alice,
    ) {
      return registry.write.register(
        [makeRegisterParams(hash, PublicationType.OTHER, opts)],
        { account: sender.account },
      );
    }

    describe("Zero", () => {
      it("varios registros sin CID siguen permitidos", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: "" });
        await register(registry, HASH_B, { ipfsHash: "" });
        assert.equal(await registry.read.totalPublications(), 2n);
      });
    });

    describe("Many", () => {
      it("registros con CIDs distintos pasan", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A });
        await register(registry, HASH_B, { ipfsHash: CID_B });
        assert.equal((await registry.read.getPublication([1n])).ipfsHash, CID_A);
        assert.equal((await registry.read.getPublication([2n])).ipfsHash, CID_B);
      });
    });

    describe("Exceptions", () => {
      it("registrar un CID ya existente con otro hash revierte con CidAlreadyRegistered(cid)", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A });
        await assert.rejects(
          register(registry, HASH_B, { ipfsHash: CID_A }),
          (err: Error) => /CidAlreadyRegistered/.test(err.message) && err.message.includes(CID_A),
        );
      });

      it("registrar un CID ya existente desde otra cuenta revierte", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A }, alice);
        await assert.rejects(
          register(registry, HASH_B, { ipfsHash: CID_A }, bob),
          /CidAlreadyRegistered/,
        );
        const pub = await registry.read.getPublication([1n]);
        assert.equal(pub.registrant.toLowerCase(), alice.account.address.toLowerCase());
      });

      it("si falla por CID duplicado no cambia el contador ni se indexan el hash y DOI nuevos", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { doi: DOI_A, ipfsHash: CID_A });
        await assert.rejects(
          register(registry, HASH_B, { doi: DOI_B, ipfsHash: CID_A }),
          /CidAlreadyRegistered/,
        );
        assert.equal(await registry.read.totalPublications(), 1n);
        await assert.rejects(registry.read.getPublication([2n]), /PublicationNotFound/);
        await assert.rejects(registry.read.getByHash([HASH_B]), /HashNotFound/);
        await assert.rejects(registry.read.getByDoi([DOI_B]), /DoiNotFound/);
      });

      it("simulate.register también revierte con CidAlreadyRegistered", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A });
        await assert.rejects(
          registry.simulate.register(
            [makeRegisterParams(HASH_B, PublicationType.OTHER, { ipfsHash: CID_A })],
            { account: alice.account },
          ),
          /CidAlreadyRegistered/,
        );
      });
    });

    describe("Interface", () => {
      it("hash y CID duplicados: gana ContentHashAlreadyRegistered", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A });
        await assert.rejects(
          register(registry, HASH_A, { ipfsHash: CID_A }),
          /ContentHashAlreadyRegistered/,
        );
      });

      it("DOI y CID duplicados: gana DoiAlreadyRegistered", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { doi: DOI_A, ipfsHash: CID_A });
        await assert.rejects(
          register(registry, HASH_B, { doi: DOI_A, ipfsHash: CID_A }),
          /DoiAlreadyRegistered/,
        );
      });
    });

    describe("Boundaries", () => {
      // El contrato compara el CID byte a byte; normalizarlo le corresponde al frontend.
      it("no normaliza el CID: el mismo CID en mayúsculas se registra aparte", async () => {
        const registry = await deployRegistry();
        await register(registry, HASH_A, { ipfsHash: CID_A });
        await register(registry, HASH_B, { ipfsHash: CID_A.toUpperCase() });
        assert.equal(await registry.read.totalPublications(), 2n);
      });
    });
  });
});
