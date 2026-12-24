# Vault Share Math

When a vault has `totalAssets` units of underlying and `totalSupply` shares outstanding, the price per share is `totalAssets / totalSupply`, assuming there is no locked profit. This price tells you how much underlying one share is worth.

**Value `N` shares.** `_shareValue(N)` multiplies the number of shares by the price per share. The result is the value of those shares in units of underlying.

```text
_shareValue(N) = N * totalAssets / totalSupply
```

**Calculate shares for a deposit of `X`.** `_issueSharesForAmount(X)` takes a deposit amount in units of underlying and calculates how many shares to mint. Divide `X` by the price per share before the deposit. Since that price is `totalAssets / totalSupply`, dividing by it is equivalent to multiplying by `totalSupply / totalAssets`.

```text
_issueSharesForAmount(X) = X * totalSupply / totalAssets
```

## Worked example

Alice owns 100 of the vault’s 1,000 outstanding shares. The vault manages 1,200 DAI and has no locked profit, so the price is `1,200 DAI ÷ 1,000 shares = 1.2 DAI per share`.

- **What are Alice’s shares worth?** Multiply her 100 shares by 1.2 DAI per share. `_shareValue(100) = 100 × 1,200 / 1,000 = 120 DAI`.
- **How many shares does Bob get for depositing 300 DAI?** Divide his deposit by the pre-deposit price of 1.2 DAI per share. `_issueSharesForAmount(300) = 300 × 1,000 / 1,200 = 250 shares`.

Bob’s deposit adds 300 DAI and 250 shares. Assets and shares both increase by 25%, so the price stays at `1,500 DAI ÷ 1,250 shares = 1.2 DAI per share`. Alice’s 100 shares are still worth 120 DAI.

Yearn V2 uses `_freeFunds()` for both calculations. It subtracts any remaining locked profit from total assets, so `_freeFunds()` equals `totalAssets` in this example.

[Zealynx Academy’s Yearn V2 vault share math lesson](https://academy.zealynx.io/modules/yearn-v2/vault-share-math)
