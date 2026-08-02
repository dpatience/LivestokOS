defmodule LivestokOs.AI.Research.OpenAlexFetcherTest do
  use ExUnit.Case, async: true

  alias LivestokOs.AI.Research.OpenAlexFetcher

  describe "reconstruct_abstract/1" do
    test "rebuilds text from OpenAlex inverted index in position order" do
      index = %{
        "mastitis" => [1],
        "Bovine" => [0],
        "is" => [2],
        "costly" => [3],
        "very" => [4, 5]
      }

      assert OpenAlexFetcher.reconstruct_abstract(index) ==
               "Bovine mastitis is costly very very"
    end

    test "returns nil for missing or empty index" do
      assert OpenAlexFetcher.reconstruct_abstract(nil) == nil
      assert OpenAlexFetcher.reconstruct_abstract(%{}) == nil
    end
  end
end
