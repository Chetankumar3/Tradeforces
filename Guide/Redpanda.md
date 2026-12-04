Steps:
1. Get "Redpanda Bootstrap servers" from Redpanda cloud and edit the env.tpl.
2. Create a topic named 'hello-world' in Redpanda cloud for results pubhlisheing.
3. Create user credentials in Redpanda cloud and edit the env.tpl.
4. Create 2 ACLs from security tab:
- ACL1: Principal: User:<username>, Resource Type: Topic, Pattern Type: Any, Operation: All, Permission Type: Allow
- ACL2: Principal: User:<username>, Resource Type: Consumer Group, Pattern Type: Any, Operation: All, Permission Type: Allow