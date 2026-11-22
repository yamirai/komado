// SPDX-License-Identifier: Apache-2.0
import { describe } from "vitest";
import { answerConflictsContract, answersContract } from "../answers-contract";
import { assetMediaTypeContract, assetsContract } from "../assets-contract";
import { authContract } from "../auth-contract";
import { cancelContract } from "../cancel-contract";
import { connectionsContract, publicOriginContract } from "../connections-contract";
import { dbContract } from "../db-contract";
import { decisionsContract } from "../decisions-contract";
import { forwardContract } from "../forward-contract";
import { deliveredContract } from "../delivered-contract";
import {
  connectionRateContract,
  limitsContract,
  secretsContract,
  uploadQuotaContract,
} from "../limits-contract";
import { meContract } from "../me-contract";
import { metricsContract } from "../metrics-contract";
import { questionsContract } from "../questions-contract";
import { readQuestionContract } from "../read-question-contract";
import { removalContract } from "../removal-contract";
import { repliesContract } from "../replies-contract";
import { requestsContract } from "../requests-contract";
import { retentionContract } from "../retention-contract";
import { scopeContract } from "../scope-contract";
import { syncContract } from "../sync-contract";
import type { OpenDb } from "./harness";

/** Every contract runs on every database the server supports (D-006). */
export function runContracts(databaseName: string, openDb: OpenDb): void {
  describe(databaseName, () => {
    describe("schema", () => dbContract(openDb));
    describe("auth", () => authContract(openDb));
    describe("me", () => meContract(openDb));
    describe("connections", () => connectionsContract(openDb));
    describe("public origin", () => publicOriginContract(openDb));
    describe("requests", () => requestsContract(openDb));
    describe("removal", () => removalContract(openDb));
    describe("questions", () => questionsContract(openDb));
    describe("read question", () => readQuestionContract(openDb));
    describe("answers", () => answersContract(openDb));
    describe("answer conflicts", () => answerConflictsContract(openDb));
    describe("cancel", () => cancelContract(openDb));
    describe("replies", () => repliesContract(openDb));
    describe("forward", () => forwardContract(openDb));
    describe("decisions", () => decisionsContract(openDb));
    describe("metrics", () => metricsContract(openDb));
    describe("delivered", () => deliveredContract(openDb));
    describe("sync", () => syncContract(openDb));
    describe("assets", () => assetsContract(openDb));
    describe("asset media types", () => assetMediaTypeContract(openDb));
    describe("scope", () => scopeContract(openDb));
    describe("limits", () => limitsContract(openDb));
    describe("upload quota", () => uploadQuotaContract(openDb));
    describe("connection rate", () => connectionRateContract(openDb));
    describe("secrets", () => secretsContract(openDb));
    describe("retention", () => retentionContract(openDb));
  });
}
