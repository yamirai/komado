// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { PGLiteSocketServer } from "@electric-sql/pglite-socket";
import pg from "pg";
import { createPostgresDb } from "../../src/adapters/postgres";

const cleanups: (() => Promise<void>)[] = [];

/**
 * A fresh PostgreSQL database for the `pg` adapter (D-067): a schema of its own on the server in
 * TEST_DATABASE_URL (CI), or else PGlite served over the PostgreSQL wire protocol.
 */
export async function openPostgres() {
  const url = process.env.TEST_DATABASE_URL;
  if (url) {
    const schema = `t_${crypto.randomUUID().replaceAll("-", "")}`;
    const client = new pg.Client({ connectionString: url });
    await client.connect();
    await client.query(`create schema ${schema}`);
    await client.end();
    cleanups.push(async () => {
      const dropper = new pg.Client({ connectionString: url });
      await dropper.connect();
      await dropper.query(`drop schema ${schema} cascade`);
      await dropper.end();
    });
    const scoped = new URL(url);
    scoped.searchParams.set("options", `-c search_path=${schema}`);
    return createPostgresDb(scoped.toString());
  }
  const database = await PGlite.create();
  const server = new PGLiteSocketServer({ db: database, port: 0, host: "127.0.0.1" });
  await server.start();
  cleanups.push(async () => {
    await server.stop();
    await database.close();
  });
  // PGlite runs one query at a time; a single connection keeps the socket server from dropping others.
  return createPostgresDb(`postgres://postgres@${server.getServerConn()}/postgres`, 1);
}

/** Stops the servers and drops the schemas opened by this test file. */
export async function closePostgres(): Promise<void> {
  for (const cleanup of cleanups.splice(0)) await cleanup();
}
