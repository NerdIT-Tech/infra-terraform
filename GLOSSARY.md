# Glossary

**Plan lock**
The single claim that lets one Terraform-changing PR have a live plan at a time. While it is held, every other Terraform-changing PR is blocked from planning.

**Holder PR**
The PR that currently owns the plan lock. It can re-plan freely while it holds the lock.

**Blocked PR**
A Terraform-changing PR that tried to plan while another PR held the plan lock. Its `Plan` check fails with a message naming the holder.

**`/plan`**
A PR comment, from someone with write access, that takes the plan lock for that PR and re-runs its plan. Refused with a reply if another PR holds the lock.

**`/unlock`**
A PR comment, from someone with write access, that force-releases the plan lock whoever holds it. For abandoned or wedged locks.
