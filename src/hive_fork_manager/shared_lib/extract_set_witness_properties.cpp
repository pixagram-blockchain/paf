#include <algorithm>
#include <cstdint>
#include "extract_set_witness_properties.hpp"

#include <hive/protocol/types.hpp>
#include <hive/protocol/asset.hpp>

#include <fc/container/flat.hpp>
#include <fc/io/json.hpp>
#include <fc/io/raw.hpp>

using namespace hive::protocol;
using witness_set_properties_props_t = fc::flat_map< fc::string, std::vector< char > >;

struct wsp_fill_helper
{
  const witness_set_properties_props_t& source;
  extract_set_witness_properties_result_t& result;

  // Pixa: the node reads the first name of a property that has two, and looks at the second only when the
  // first is missing. A witness can sign both, so the order here is the order of the node.
  template<typename T>
  void try_fill(const fc::string& pname, const fc::string& first_pname = fc::string{})
  {
    auto itr = first_pname != fc::string{} ? source.find( first_pname ) : source.end();

    if( itr == source.end() )
      itr = source.find( pname );

    if(itr != source.end())
    {
      T unpack_result;
      fc::raw::unpack_from_vector<T>(itr->second, unpack_result);
      result[pname] = fc::json::to_string(unpack_result);
    }
  }

  // Pixa: the names a witness adds to its blacklists or takes off them (pixacore 1.32.1, hardfork 32).
  // Before the hardfork the node does not read these properties and accepts whatever they contain, so a
  // value that is not a list of account names can stand in a block: such a property is left out.
  void try_fill_account_names(const fc::string& pname)
  {
    auto itr = source.find( pname );
    if( itr == source.end() )
      return;

    try
    {
      fc::flat_set<account_name_type> names;
      fc::raw::unpack_from_vector(itr->second, names);
      if( std::all_of( names.begin(), names.end(), is_account_name ) )
        result[pname] = fc::json::to_string(names);
    }
    catch( const fc::exception& )
    {
    }
  }

  // As text a name ends at its first zero byte: what stands behind one is compared here.
  static bool is_account_name(const account_name_type& name)
  {
    const std::string text = name;
    return !text.empty() && text.find_first_not_of( "abcdefghijklmnopqrstuvwxyz0123456789-." ) == std::string::npos
      && account_name_type( text ) == name;
  }
};

void extract_set_witness_properties_from_flat_map(extract_set_witness_properties_result_t& output, const fc::flat_map<fc::string, std::vector<char>>& _input)
{
  wsp_fill_helper helper{ _input, output };

  helper.try_fill<public_key_type>("key");
  helper.try_fill<asset>("account_creation_fee");
  helper.try_fill<uint32_t>("maximum_block_size");
  helper.try_fill<uint16_t>("hbd_interest_rate", "sbd_interest_rate");
  helper.try_fill<int32_t>("account_subsidy_budget");
  helper.try_fill<uint32_t>("account_subsidy_decay");
  helper.try_fill<public_key_type>("new_signing_key");
  helper.try_fill<price>("hbd_exchange_rate", "sbd_exchange_rate");
  helper.try_fill<fc::string>("url");
  helper.try_fill_account_names("transfer_blacklist_add");
  helper.try_fill_account_names("transfer_blacklist_remove");
  helper.try_fill_account_names("vote_blacklist_add");
  helper.try_fill_account_names("vote_blacklist_remove");
}

void extract_set_witness_properties_from_string(extract_set_witness_properties_result_t& output, const fc::string& _input)
{
  witness_set_properties_props_t input_properties{};
  fc::from_variant(fc::json::from_string(_input, fc::json::format_validation_mode::relaxed), input_properties);
  extract_set_witness_properties_from_flat_map(output, input_properties);
}
