// SPDX-License-Identifier: Apache-2.0

export interface ProbeTable {
  id: string;
  label: string;
  created_at: string;
}

export interface Database {
  probes: ProbeTable;
}
