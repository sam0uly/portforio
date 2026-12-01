import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

const USERNAME = process.env.GH_USERNAME || 'sam0uly';
const OUT_FILE = resolve(process.cwd(), 'public/github-stats.json');
const GRAPHQL_ENDPOINT = 'https://api.github.com/graphql';

function resolveToken() {
  const fromEnv = process.env.GH_STATS_TOKEN || process.env.GH_TOKEN || process.env.GITHUB_TOKEN;
  if (fromEnv && fromEnv.trim()) {
    return fromEnv.trim();
  }
  try {
    const out = execFileSync('gh', ['auth', 'token'], {
      stdio: ['ignore', 'pipe', 'ignore'],
      encoding: 'utf8',
    }).trim();
    if (out) return out;
  } catch {
    // Fall through to missing token error
  }
  throw new Error('No GitHub token found. Set GH_STATS_TOKEN / GH_TOKEN or sign in with `gh auth login`.');
}

async function graphql(token, query, variables = {}) {
  const res = await fetch(GRAPHQL_ENDPOINT, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      'User-Agent': 'portforio-github-stats',
    },
    body: JSON.stringify({ query, variables }),
  });

  if (!res.ok) {
    const body = await res.text();
    throw new Error(`GitHub GraphQL HTTP ${res.status}: ${body.slice(0, 300)}`);
  }

  const json = await res.json();
  if (json.errors?.length) {
    throw new Error(`GitHub GraphQL errors: ${json.errors.map((e) => e.message).join('; ')}`);
  }
  return json.data;
}

function readExistingStats() {
  if (!existsSync(OUT_FILE)) return null;
  try {
    return JSON.parse(readFileSync(OUT_FILE, 'utf8'));
  } catch {
    return null;
  }
}

async function fetchOverview(token) {
  const query = `
    query($login: String!) {
      user(login: $login) {
        organizations(first: 50) {
          nodes { login }
        }
        contributionsCollection {
          totalCommitContributions
          restrictedContributionsCount
          contributionCalendar {
            totalContributions
            weeks {
              contributionDays {
                date
                contributionCount
              }
            }
          }
        }
        pullRequests(first: 1, states: [OPEN, MERGED, CLOSED]) {
          totalCount
        }
      }
    }
  `;
  const data = await graphql(token, query, { login: USERNAME });
  if (!data.user) {
    throw new Error(`GitHub user not found: ${USERNAME}`);
  }
  return data.user;
}

async function fetchAllPublicPrs(token) {
  const query = `
    query($q: String!, $cursor: String) {
      search(query: $q, type: ISSUE, first: 100, after: $cursor) {
        issueCount
        pageInfo { hasNextPage endCursor }
        nodes {
          ... on PullRequest {
            number
            title
            url
            state
            createdAt
            mergedAt
            additions
            deletions
            repository {
              nameWithOwner
              isPrivate
            }
          }
        }
      }
    }
  `;

  const prs = [];
  let cursor = null;
  let hasNextPage = true;
  const searchQuery = `is:pr author:${USERNAME} is:public sort:updated-desc`;

  while (hasNextPage) {
    const data = await graphql(token, query, { q: searchQuery, cursor });
    const search = data.search;
    for (const node of search.nodes || []) {
      if (!node || !node.repository || node.repository.isPrivate) continue;
      const dateStr = (node.mergedAt || node.createdAt || '').slice(0, 10);
      prs.push({
        number: node.number,
        title: node.title,
        url: node.url,
        state: node.state,
        repo: node.repository.nameWithOwner,
        date: dateStr,
        additions: node.additions ?? 0,
        deletions: node.deletions ?? 0,
      });
    }
    hasNextPage = Boolean(search.pageInfo?.hasNextPage);
    cursor = search.pageInfo?.endCursor || null;
    if (prs.length >= 250) break;
  }

  prs.sort((a, b) => {
    if (a.date !== b.date) return b.date.localeCompare(a.date);
    return b.number - a.number;
  });

  return prs;
}

async function fetchUserRepos(token) {
  const query = `
    query($login: String!, $cursor: String) {
      user(login: $login) {
        repositories(
          first: 100
          after: $cursor
          ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]
          isFork: false
        ) {
          nodes {
            nameWithOwner
            stargazerCount
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
  `;

  const repos = [];
  let cursor = null;
  let hasNextPage = true;

  while (hasNextPage) {
    const data = await graphql(token, query, { login: USERNAME, cursor });
    const connection = data.user?.repositories;
    if (!connection) break;
    for (const node of connection.nodes || []) {
      if (node?.nameWithOwner) repos.push(node);
    }
    hasNextPage = Boolean(connection.pageInfo?.hasNextPage);
    cursor = connection.pageInfo?.endCursor || null;
  }

  return repos;
}

async function fetchOrgRepos(token, orgLogin) {
  const query = `
    query($login: String!, $cursor: String) {
      organization(login: $login) {
        repositories(first: 100, after: $cursor, isFork: false) {
          nodes {
            nameWithOwner
            stargazerCount
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
  `;

  const repos = [];
  let cursor = null;
  let hasNextPage = true;

  while (hasNextPage) {
    const data = await graphql(token, query, { login: orgLogin, cursor });
    const connection = data.organization?.repositories;
    if (!connection) break;
    for (const node of connection.nodes || []) {
      if (node?.nameWithOwner) repos.push(node);
    }
    hasNextPage = Boolean(connection.pageInfo?.hasNextPage);
    cursor = connection.pageInfo?.endCursor || null;
  }

  return repos;
}

async function main() {
  const token = resolveToken();
  const existing = readExistingStats();
  const isLimitedCiToken = process.env.GITHUB_ACTIONS === 'true' && process.env.HAS_STATS_TOKEN !== 'true';

  if (isLimitedCiToken) {
    console.warn(
      '[github-stats] GH_STATS_TOKEN secret is not set; using default GITHUB_TOKEN (private PRs and non-public org memberships will be omitted by GitHub API).'
    );
  }

  const [user, publicPrs, userRepos] = await Promise.all([
    fetchOverview(token),
    fetchAllPublicPrs(token),
    fetchUserRepos(token),
  ]);

  const fetchedOrgs = (user.organizations?.nodes || []).map((n) => n.login).filter(Boolean);
  const orgSet = new Set(fetchedOrgs);
  if (isLimitedCiToken && Array.isArray(existing?.orgs)) {
    for (const org of existing.orgs) orgSet.add(org);
  }
  const orgs = Array.from(orgSet);

  const starMap = new Map();
  for (const repo of userRepos) {
    starMap.set(repo.nameWithOwner, repo.stargazerCount || 0);
  }
  for (const org of orgs) {
    try {
      const orgRepos = await fetchOrgRepos(token, org);
      for (const repo of orgRepos) {
        starMap.set(repo.nameWithOwner, repo.stargazerCount || 0);
      }
    } catch (err) {
      console.warn(`[github-stats] skipping org ${org}: ${err.message}`);
    }
  }

  let totalStars = 0;
  for (const count of starMap.values()) {
    totalStars += count;
  }

  const calendar = user.contributionsCollection.contributionCalendar;
  const fetchedCommits =
    (user.contributionsCollection.totalCommitContributions || 0) +
    (user.contributionsCollection.restrictedContributionsCount || 0);
  const fetchedPrCount = user.pullRequests?.totalCount || publicPrs.length;

  const prsTotal =
    isLimitedCiToken && typeof existing?.prs === 'number'
      ? Math.max(fetchedPrCount, existing.prs)
      : fetchedPrCount;

  const stats = {
    username: USERNAME,
    profileUrl: `https://github.com/${USERNAME}`,
    orgs,
    totalContributions: calendar.totalContributions,
    commits: fetchedCommits,
    prs: prsTotal,
    stars: totalStars,
    fetchedAt: new Date().toISOString(),
    weeks: (calendar.weeks || []).map((week) =>
      (week.contributionDays || []).map((day) => ({
        date: day.date,
        count: day.contributionCount,
      }))
    ),
    recentPrs: publicPrs,
  };

  const tmpFile = `${OUT_FILE}.tmp`;
  writeFileSync(tmpFile, `${JSON.stringify(stats, null, 2)}\n`, 'utf8');
  renameSync(tmpFile, OUT_FILE);

  console.log(
    `[github-stats] updated ${OUT_FILE}: ${stats.totalContributions} contributions, ${stats.commits} commits, ${stats.prs} PRs (${stats.recentPrs.length} public listed), ${stats.stars} stars across ${starMap.size} repos (${orgs.join(', ')})`
  );
}

main().catch((err) => {
  console.error(`[github-stats] failed: ${err.message}`);
  process.exit(1);
});
