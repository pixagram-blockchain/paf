# PAF

PAF, the Pixa Application Framework, is [HAF](https://gitlab.syncad.com/hive/haf) (the Hive Application
Framework) for [Pixagram](https://pixagram.com), the pixel-art blockchain forked from
[Hive](https://hive.io). PAF runs a Pixagram node with a plugin, the SQL serializer, that writes every
block, transaction and operation into PostgreSQL as it arrives. Applications then read the chain with
SQL instead of polling a node, and PAF rewinds their data on its own when a block is forked out.

On Pixagram, PAF is the database under the social and NFT APIs: [Pixamind](https://github.com/pixagram-blockchain/pixamind)
indexes it to serve `bridge.*` and the rest of the social API that Hivemind serves on Hive.

- Docker image: `pixarex/paf:<version>`, from 1.32.1 on. 1.31.1 was published under the name this
  repository had before, as `pixarex/haf:1.31.1`
- Docs: https://pixa.org/wiki/

## Where it fits

| Repository | What it is | Image |
|---|---|---|
| [pixacore](https://github.com/pixagram-blockchain/pixacore) | The blockchain node, `hived`. PAF builds it from the `hive` submodule | `pixarex/pixacore` |
| **paf** (this repository) | That node plus the SQL serializer, PostgreSQL 17 and the `hive_fork_manager` extension | `pixarex/paf` |
| [pixamind](https://github.com/pixagram-blockchain/pixamind) | Indexer and social API that replaces Hivemind. It runs as an application inside PAF's database | `pixarex/pixamind` |
| [pixa-node-api](https://github.com/pixagram-blockchain/pixa-node-api) | The Docker Compose setup of a public API node: pixacore, PAF, Pixamind, Jussi and Caddy | |

A witness does not need PAF: [pixa-node-witness](https://github.com/pixagram-blockchain/pixa-node-witness)
runs pixacore alone.

## Names

This repository used to be named `haf`. PAF is the name of the repository, of its image and of the
framework as Pixagram runs it. Inside, everything keeps the names HAF gave it, so that an application
written for HAF runs unchanged and Hive's releases can still be merged:

- the database `haf_block_log`, the roles `haf_admin` and `haf_app_admin`;
- the schemas `hive` and `hafd`, and the extension `hive_fork_manager`;
- the directories `haf_db_store/` and `haf_postgresql_conf.d/` of the data directory;
- variables such as `HAF_CI_MODE`, and the files and folders of the sources.

## Versions

The image is tagged with the version of the node it holds: the image of version 1.32.1 holds the node
of `pixarex/pixacore:1.32.1`. Run the two at the same version. The `mainnet` tag follows the current
mainnet release.

| Version | Image | Notes |
|---|---|---|
| 1.32.1 | `pixarex/paf:1.32.1` | The first image published as PAF. The node of hardfork 32 (**31 December 2026 at 12:00 UTC**): limits on conversions between PXS and PIXA, and blacklists of the witnesses; see [doc/pixa_node_1.32.1.md](doc/pixa_node_1.32.1.md) for what applications see |
| 1.31.1 | `pixarex/haf:1.31.1` | Published under the earlier name, and `pixarex/haf:mainnet` stays on it. The node of hardfork 31, which activated on **21 December 2026 at 12:00 UTC**. Adds the NFT operations; see [doc/pixa_node_1.31.0.md](doc/pixa_node_1.31.0.md) for what applications see |
| up to 1.30.1 | `pixadock/pixagram-haf` | Published under an older name. Same image, older node |

The data directory keeps its old name: in pixa-node-api it is `pixagram-haf/`, mounted at
`/home/hived/datadir`. It holds the node's `blockchain/` and PostgreSQL's `haf_db_store/`. To override
PostgreSQL settings, put a `.conf` file in `pixagram-haf/haf_postgresql_conf.d/`. The defaults are
sized for full Hive (16 GB of shared buffers), so a machine with less than about 24 GB of RAM has to
lower them; pixa-node-api's README shows how.

## Run it

Use [pixa-node-api](https://github.com/pixagram-blockchain/pixa-node-api). It sets up the data
directory, the PostgreSQL roles Pixamind needs (`PG_ACCESS`), the open-file limits and the health
check, and starts PAF after pixacore so it can sync from it.

The image's entrypoint, `/home/hived/docker_entrypoint.sh`, creates the database on first start,
starts PostgreSQL (database `haf_block_log`, port 5432) and then the node. It reads these variables,
among others:

| Variable | Default | |
|---|---|---|
| `DATADIR` | `/home/hived/datadir` | Node and database data |
| `HTTP_PORT`, `WS_PORT`, `P2P_PORT` | `8091`, `8090`, `2001` | The node's ports. pixa-node-api uses `7778`, `8092` and `2002` |
| `PG_ACCESS` | apps and pghero from `172.0.0.0/8` | Lines written to `pg_hba.conf` |
| `HIVED_UID` | `1000` | The uid the node runs as |

**`HIVED_UID` with a value other than 1000 does not work in `pixarex/haf:1.31.1`.** The entrypoint
printed that it remapped the user, but the node kept uid 1000 and failed on a data directory owned by
another user. The fix ([#7](https://github.com/pixagram-blockchain/paf/pull/7)) is merged on `main`, so
every image published as `pixarex/paf` has it. With `pixarex/haf:1.31.1`, give the data directory to
uid 1000, as pixa-node-api's `init_permissions` service does.

## Build

```bash
git clone --recursive https://github.com/pixagram-blockchain/paf.git
cd paf
docker build --target=instance -t paf:local .
```

`--recursive` brings the `hive` submodule, which is pixacore at the pinned commit. The full build
compiles the node and the extension and takes a long time and a lot of disk.
The base images come from Docker Hub mirrors under `pixadock/`, so a build never touches Hive's
registry.

To build against a newer pixacore, move the submodule and commit it:

```bash
git -C hive fetch origin && git -C hive checkout <pixacore commit or tag>
git add hive && git commit -m "Pin pixacore <version>"
```

## Release

[`.github/workflows/docker-image.yml`](.github/workflows/docker-image.yml) builds the image and checks
it: the node inside must be a mainnet build of the pinned pixacore commit, the extension must carry
this commit's name, and a first start on an empty data directory must create the database and open
it. It runs on:

| Event | What happens |
|---|---|
| A pull request that changes what the image is built from | Builds and checks. Pushes nothing |
| A published GitHub release | Builds, checks and pushes `pixarex/paf:<version>`, then moves `mainnet` to it unless the release is a pre-release |
| A manual run (Actions, then *Docker image*, then *Run workflow*) | Builds and checks. Pushes only with `push` ticked, and moves `mainnet` only with `mainnet` ticked as well |

Merging to `main` publishes nothing. To release:

1. Pin the pixacore version in `hive` and merge it.
2. Publish a GitHub release whose tag is `v` plus the node's version, for example `v1.32.1`. The
   workflow fails if the tag and the node disagree.
3. Check that `pixarex/paf:<version>` is on Docker Hub, then move pixa-node-api to it.

Pushing needs the secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` (a token that can write to
`pixarex/paf`), set on this repository or the organization. The workflow checks them before the long
build, so a missing or read-only token fails before anything is compiled.

## Building an application on PAF

PAF's SQL interface is HAF's, so Hive's documentation applies:

- [doc/HAF_Overview.md](doc/HAF_Overview.md): how HAF works (upstream's README)
- [src/hive_fork_manager/Readme.md](src/hive_fork_manager/Readme.md): the `hive` schema and the API applications use
- [src/sql_serializer/README.md](src/sql_serializer/README.md): the plugin that fills the database
- [doc/HAF_Detailed_Deployment.md](doc/HAF_Detailed_Deployment.md): building and deploying by hand

What differs on Pixagram are the operations: from 1.31 the chain has NFT operations (ids 37, 93 and 94),
described in [doc/pixa_node_1.31.0.md](doc/pixa_node_1.31.0.md), and from 1.32 virtual operations for
conversions that come back and for restricted accounts (ids 95 and 96), described in
[doc/pixa_node_1.32.1.md](doc/pixa_node_1.32.1.md).

## Credits

This is a fork of [HAF](https://gitlab.syncad.com/hive/haf), developed by the Hive community and
[Syncad](https://gitlab.syncad.com/hive). The changes for Pixagram are the pinned node, the base image
mirrors, PostgreSQL 17, the entrypoint fixes and the GitHub release workflow. Provided as is, without
warranty.
