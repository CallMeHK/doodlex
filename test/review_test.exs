defmodule Doodlex.ReviewCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      import Doodlex.ReviewCase
      @moduletag :tmp_dir
    end
  end

  def skill, do: ".agents/skills/doodlex-review"

  # Exercise real Git hooks and a local bare remote. Keep the tests offline.
  setup %{tmp_dir: dir} do
    File.cp!("review", Path.join(dir, "review"))
    File.cp!("commit", Path.join(dir, "commit"))
    File.mkdir_p!(Path.join(dir, skill()))
    File.cp_r!(skill(), Path.join(dir, skill()))

    File.write!(Path.join(dir, "codex"), ~S"""
    #!/usr/bin/env python3
    import json, sys
    from pathlib import Path
    args = sys.argv
    assert args[1] == "exec" and "--ephemeral" in args
    assert args[args.index("--sandbox") + 1] == "read-only"
    assert "doodlex-review" in sys.stdin.read()
    assert not Path("source/.local-ops").exists()
    assert not Path("source/.git").exists()
    patch = Path("changes.patch").read_text()
    value = Path("source/status").read_text().strip()
    assert "+" + value in patch
    report = Path(args[args.index("--output-last-message") + 1])
    if value == "offline":
        sys.exit(7)
    if value == "broken":
        report.write_text("bad response")
        sys.exit(0)
    findings = []
    if value.startswith("P"):
        findings.append(dict(priority=value, path="status", line=1,
                             impact="A specific regression", fix="Restore the check"))
    report.write_text(json.dumps(dict(complete=value != "incomplete",
                                      summary="Reviewed " + value, findings=findings)))
    """)

    File.chmod!(Path.join(dir, "codex"), 0o755)
    git!(dir, ~w(init -q -b master --template=))
    git!(dir, ~w(init -q --bare -b master --template= remote.git))
    git!(dir, ~w(config user.email test@example.test))
    git!(dir, ~w(config user.name Tester))
    git!(dir, ~w(remote add origin ./remote.git))
    File.write!(Path.join(dir, "VERSION"), "0.1.0\n")
    File.write!(Path.join(dir, "status"), "initial\n")
    git!(dir, ~w(add VERSION status))
    git!(dir, ["commit", "-qm", "Initial\n\nImpact: patch\nSemVer: 0.1.0"])
    git!(dir, ~w(push -qu origin master))
    assert {_, 0} = install(dir)
    :ok
  end

  def install(dir), do: run(dir, Path.join(dir, "review"), ["--install"])
  def push(dir, ref), do: run(dir, "git", ["push", "origin", ref])
  def remote_tip(dir), do: git!(dir, ~w(--git-dir=remote.git rev-parse master))

  def commit(dir, value, impact \\ "patch") do
    File.write!(Path.join(dir, "status"), value <> "\n")
    git!(dir, ~w(add status))
    assert {_, 0} = run(dir, Path.join(dir, "commit"), [impact, value])
  end

  def git!(dir, args) do
    {output, 0} = run(dir, "git", args)
    String.trim(output)
  end

  def run(dir, command, args) do
    System.cmd(command, args,
      cd: dir,
      env: [
        {"PATH", dir <> ":" <> System.fetch_env!("PATH")},
        {"GIT_CONFIG_GLOBAL", "/dev/null"},
        {"GIT_CONFIG_NOSYSTEM", "1"}
      ],
      stderr_to_stdout: true
    )
  end
end

defmodule Doodlex.ReviewTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p0
  test "rejects the exact outgoing commit and accepts the corrected range", %{tmp_dir: dir} do
    base = remote_tip(dir)
    commit(dir, "P1")
    commit(dir, "fixed")
    File.write!(Path.join(dir, "status"), "P0")
    File.mkdir!(Path.join(dir, ".local-ops"))

    assert {message, 1} = push(dir, "HEAD~1:refs/heads/master")
    assert message =~ "REJECTED"
    assert message =~ "[P1] status:1"
    assert message =~ "Restore the check"
    assert remote_tip(dir) == base

    assert {message, 0} = push(dir, "master")
    assert message =~ "Reviewed fixed"
    assert remote_tip(dir) == git!(dir, ~w(rev-parse HEAD))
  end

  @tag priority: :p1
  test "an advisory permits a new branch push", %{tmp_dir: dir} do
    commit(dir, "P2")
    assert {message, 0} = push(dir, "HEAD:refs/heads/topic")
    assert message =~ "[P2] status:1"
    assert message =~ "APPROVED"
  end
end

defmodule Doodlex.ReviewRemoteTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p1
  test "a second remote cannot borrow origin's reviewed master tip", %{tmp_dir: dir} do
    git!(dir, ~w(init -q --bare -b master --template= other.git))
    git!(dir, ~w(remote add other ./other.git))
    commit(dir, "P2")
    assert {_, 0} = push(dir, "master")

    # This tip is already on origin. The empty destination still needs a review.
    assert {message, 0} = run(dir, "git", ~w(push other HEAD:refs/heads/topic))
    assert message =~ "Independent Doodlex review"
    assert message =~ "Reviewed P2"
  end

  @tag priority: :p1
  test "a new topic uses its own remote's master as the fork point", %{tmp_dir: dir} do
    git!(dir, ~w(init -q --bare -b master --template= other.git))
    git!(dir, ~w(remote add other ./other.git))
    git!(dir, ~w(push other master))
    other = git!(dir, ~w(rev-parse --short=10 other/master))
    commit(dir, "first")
    assert {_, 0} = push(dir, "master")
    commit(dir, "second")
    assert {message, 0} = run(dir, "git", ~w(push other HEAD:refs/heads/topic))
    assert message =~ "Independent Doodlex review #{other}.."
  end

  @tag priority: :p1
  test "a separate push URL cannot reuse the fetch repository's baseline", %{tmp_dir: dir} do
    git!(dir, ~w(init -q --bare -b master --template= publish.git))
    git!(dir, ~w(remote set-url --push origin ./publish.git))
    assert {message, 0} = push(dir, "HEAD:refs/heads/published")
    assert message =~ "Independent Doodlex review"
    assert message =~ "Reviewed initial"
  end
end

defmodule Doodlex.ReleaseImpactTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p1
  test "one release per push uses the largest pending impact", %{tmp_dir: dir} do
    for {value, impact, version} <- [
          {"fix", "patch", "0.1.1"},
          {"feature", "minor", "0.2.0"},
          {"followup", "patch", "0.2.0"}
        ] do
      commit(dir, value, impact)
      assert git!(dir, ~w(show HEAD:VERSION)) == version
      assert git!(dir, ~w(log -1 --format=%B)) =~ "Impact: #{impact}\nSemVer: #{version}"
    end

    assert {_, 0} = push(dir, "master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "0.2.0"
    commit(dir, "next")
    assert {_, 0} = push(dir, "master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "0.2.1"
    commit(dir, "breaking", "major")
    assert {_, 0} = push(dir, "master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "1.0.0"
  end

  @tag priority: :p1
  test "rejection and correction leave the pending patch version unchanged", %{tmp_dir: dir} do
    commit(dir, "P1")
    assert {_, 1} = push(dir, "master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "0.1.0"
    commit(dir, "corrected")
    assert {_, 0} = push(dir, "master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "0.1.1"
  end
end

defmodule Doodlex.ReleaseCommitTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p2
  test "a partial push retains the pending feature's impact", %{tmp_dir: dir} do
    commit(dir, "first", "minor")
    commit(dir, "second", "minor")
    assert {_, 0} = push(dir, "HEAD~1:refs/heads/master")
    assert git!(dir, ~w(show origin/master:VERSION)) == "0.2.0"
    assert {_, 1} = push(dir, "master")
    commit(dir, "correction", "patch")
    assert git!(dir, ~w(show HEAD:VERSION)) == "0.3.0"
    assert {_, 0} = push(dir, "master")
  end

  @tag priority: :p1
  test "a restored working file cannot hide a staged version edit", %{tmp_dir: dir} do
    version = Path.join(dir, "VERSION")
    File.write!(version, "1.0.0\n")
    git!(dir, ~w(add VERSION))
    File.write!(version, "0.1.0\n")
    assert {message, 1} = run(dir, Path.join(dir, "commit"), ["patch", "fix"])
    assert message =~ "conflicting staged edit"
    assert git!(dir, ~w(show :VERSION)) == "1.0.0"
    assert File.read!(version) == "0.1.0\n"
  end

  @tag priority: :p1
  test "commit-msg rejects missing, ambiguous or incorrect trailers", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "VERSION"), "0.1.1\n")
    git!(dir, ~w(add VERSION))

    for trailers <- [
          "Impact: patch",
          "SemVer: 0.1.1",
          "Impact: patch\nImpact: minor\nSemVer: 0.1.1",
          "Impact: unknown\nSemVer: 0.1.1",
          "Impact: patch\nSemVer: 0.1.01",
          "Impact: patch\nSemVer: 0.1.2",
          "Impact: major\nSemVer: 0.1.1"
        ] do
      assert {message, 1} = run(dir, "git", ["commit", "-qm", "Summary\n\n#{trailers}"])
      assert message =~ "Release check failed"
    end
  end
end

defmodule Doodlex.ReleaseHistoryTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p1
  test "a versioned branch cannot go backwards by omitting new commits", %{tmp_dir: dir} do
    previous = remote_tip(dir)
    commit(dir, "published")
    assert {_, 0} = push(dir, "master")
    published = remote_tip(dir)
    File.write!(Path.join(dir, "rewind"), "HEAD #{previous} refs/heads/master #{published}\n")
    assert {message, 1} = run(dir, "sh", ["-c", ".git/hooks/pre-push origin < rewind"])
    assert message =~ "must advance the release"
  end

  @tag priority: :p2
  test "the committed version must match exactly, including whitespace", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "VERSION"), "0.1.1 \n")
    git!(dir, ~w(add VERSION))
    text = "Fix\n\nImpact: patch\nSemVer: 0.1.1"
    assert {message, 1} = run(dir, "git", ["commit", "-qm", text])
    assert message =~ "Expected a release SemVer"
  end

  @tag priority: :p1
  test "a valid tip cannot hide an untagged commit made without hooks", %{tmp_dir: dir} do
    # Simulate receiving a commit from a clone without the hook.
    git!(dir, ~w(-c core.hooksPath=/dev/null commit --allow-empty -qm untagged))
    commit(dir, "valid")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Invalid release metadata"
    refute message =~ "Independent Doodlex review"
  end

  @tag priority: :p1
  test "the remote tip must advance even if the commit hook was missing", %{tmp_dir: dir} do
    git!(dir, [
      "-c",
      "core.hooksPath=/dev/null",
      "commit",
      "--allow-empty",
      "-qm",
      "Stale\n\nImpact: patch\nSemVer: 0.1.0"
    ])

    assert {message, 1} = push(dir, "master")
    assert message =~ "Push needs at least 0.1.1"
  end
end

defmodule Doodlex.ReviewFailureTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p0
  test "one blocker stops a multi-branch push", %{tmp_dir: dir} do
    base = remote_tip(dir)
    commit(dir, "P3")
    commit(dir, "P0")
    assert {message, 1} = run(dir, "git", ~w(push origin HEAD~1:refs/heads/topic master))
    assert message =~ "REJECTED"
    assert remote_tip(dir) == base
    assert git!(dir, ~w(--git-dir=remote.git branch --list topic)) == ""
  end

  @tag priority: :p1
  test "review failures and invalid output never grant approval", %{tmp_dir: dir} do
    base = remote_tip(dir)

    for result <- ["offline", "broken", "incomplete", "P9"] do
      commit(dir, result)
      assert {message, 1} = push(dir, "master")
      assert message =~ "No approval"
      assert remote_tip(dir) == base
    end
  end
end

defmodule Doodlex.ReviewPrivacyTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p0
  test "a tracked database stops the push before invoking the reviewer", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "doodlex.db"), "fixture")
    git!(dir, ~w(add -f doodlex.db))
    commit(dir, "P4")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
  end

  @tag priority: :p0
  test "deleting a secret does not remove it from outgoing history", %{tmp_dir: dir} do
    base = remote_tip(dir)
    File.write!(Path.join(dir, ".secret"), "fixture")
    git!(dir, ~w(add -f .secret))
    commit(dir, "accidental")
    git!(dir, ~w(rm .secret))
    commit(dir, "corrected")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
    assert remote_tip(dir) == base
  end

  @tag priority: :p0
  test "a rewrite cannot send private lines from the previous tip", %{tmp_dir: dir} do
    clean = remote_tip(dir)
    File.write!(Path.join(dir, ".secret"), "fixture")
    git!(dir, ~w(add -f .secret))
    commit(dir, "accidental")
    old = git!(dir, ~w(rev-parse HEAD))

    # Simulate Git's input for a rewind without force-pushing anything.
    File.write!(Path.join(dir, "update"), "HEAD #{clean} refs/heads/master #{old}\n")
    assert {message, 1} = run(dir, "sh", ["-c", ".git/hooks/pre-push < update"])
    assert message =~ "Private files"
  end

  @tag priority: :p0
  test "SQLite rollback journals stay out of the review", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "doodlex.db-journal"), "fixture")
    git!(dir, ~w(add -f doodlex.db-journal))
    commit(dir, "journal")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
  end
end

defmodule Doodlex.ReviewInstallTest do
  use Doodlex.ReviewCase, async: true

  @tag priority: :p1
  test "the installed reviewer works when the branch lacks the review files", %{tmp_dir: dir} do
    File.rename!(Path.join(dir, "review"), Path.join(dir, "old-review"))
    File.rename!(Path.join(dir, skill()), Path.join(dir, "old-skill"))
    commit(dir, "P1")
    assert {message, 1} = push(dir, "master")
    assert message =~ "REJECTED"
  end

  @tag priority: :p2
  test "install is repeatable and preserves other hooks", %{tmp_dir: dir} do
    assert {_, 0} = install(dir)
    path = Path.join(dir, ".git/hooks/pre-push")
    File.write!(path, "other hook")
    assert {message, 1} = install(dir)
    assert message =~ "preserved"
    assert File.read!(path) == "other hook"
  end

  @tag priority: :p2
  test "an existing commit-msg hook prevents a partial installation", %{tmp_dir: dir} do
    path = Path.join(dir, ".git/hooks/commit-msg")
    File.write!(path, "custom")
    assert {message, 1} = install(dir)
    assert message =~ "preserved"
    assert File.read!(path) == "custom"
  end
end

defmodule Doodlex.ReleaseTest do
  use Doodlex.ReviewCase, async: true

  setup %{tmp_dir: dir} do
    File.mkdir!(Path.join(dir, "ops"))

    for {name, body} <- [
          {"check",
           ~S"""
           test "$1" = release
           test "$DOODLEX_CHECK_REVISION" = "$(git rev-parse HEAD)"
           touch checking
           for i in $(seq 1 100); do
             if test -f building; then break; fi
             sleep 0.05
           done
           test -f building
           test ! -f fail-check
           """},
          {"ops/preflight",
           ~S"""
           test "$2" = "$(git rev-parse HEAD)"
           test ! -f fail-preflight
           """},
          {"ops/build",
           ~S"""
           test "$1" = "$(git rev-parse HEAD)"
           touch building
           for i in $(seq 1 100); do
             if test -f checking; then break; fi
             sleep 0.05
           done
           test -f checking
           test ! -f fail-build
           echo "$1" > "$2"
           """}
        ] do
      path = Path.join(dir, name)
      File.write!(path, "#!/bin/sh\nset -eu\n" <> body)
      File.chmod!(path, 0o755)
    end

    :ok
  end

  defp publish(dir) do
    run(dir, Path.join(dir, "review"), ["--publish", git!(dir, ~w(rev-parse HEAD)), "artifact"])
  end

  @tag priority: :p0
  test "concurrent gates publish only the reviewed and built revision", %{tmp_dir: dir} do
    commit(dir, "good")
    assert {output, 0} = publish(dir)
    assert output =~ "Reviewed good"
    assert remote_tip(dir) == git!(dir, ~w(rev-parse HEAD))
    assert String.trim(File.read!(Path.join(dir, "artifact"))) == remote_tip(dir)
  end

  for failure <- ~w(fail-check fail-build fail-preflight P1) do
    @tag priority: :p0
    test "blocks release on #{failure}", %{tmp_dir: dir} do
      base = remote_tip(dir)
      commit(dir, unquote(failure))
      File.touch!(Path.join(dir, unquote(failure)))
      assert {output, 1} = publish(dir)
      assert output =~ "Reviewed " <> unquote(failure)
      assert remote_tip(dir) == base
    end
  end

  @tag priority: :p0
  test "rejects a negotiated remote base different from origin/master", %{tmp_dir: dir} do
    base = remote_tip(dir)
    commit(dir, "first")
    git!(dir, ~w(push origin master))
    published = remote_tip(dir)
    git!(dir, ["update-ref", "refs/remotes/origin/master", base])
    commit(dir, "second")
    assert {output, 1} = publish(dir)
    assert output =~ "Unexpected outgoing release range"
    assert remote_tip(dir) == published
    refute File.exists?(Path.join(dir, "checking"))
  end

  @tag priority: :p1
  test "stale installed reviewer cannot publish", %{tmp_dir: dir} do
    commit(dir, "good")
    File.write!(Path.join(dir, "review"), "\n", [:append])
    assert {output, 1} = publish(dir)
    assert output =~ "Stale installed reviewer"
    refute File.exists?(Path.join(dir, "checking"))
  end
end
