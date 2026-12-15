# Glossary

**Plan lock**
The single claim that lets one terraform-changing pull request have a live plan at a time. While it is held, every other terraform-changing pull request is blocked from planning.

**Holder PR**
The pull request that currently owns the plan lock. It can re-plan freely while it holds the lock.

**Blocked PR**
A terraform-changing pull request that tried to plan while another pull request held the plan lock. Its `Plan` check fails with a message naming the holder.
