from langchain_core.tools import tool
from core.retriever import get_chroma_wheat_retriever
from langchain_core.documents import Document
from typing import List, Optional
import logging

logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

@tool
def wheat_info_tool(query: str, variety_type: Optional[str] = None, top_k: int = 3) -> str:
    """
    Retrieves detailed information about wheat varieties, their characteristics, and rust resistance profiles.
    Use this tool to find information about specific wheat varieties, their growing seasons, disease resistance, and farming recommendations.
    
    Args:
        query (str): The search query
        variety_type (str, optional): Specific wheat variety type to search.
                                     One of: "Winter", "Spring", "Durum". 
                                     If None, searches all varieties.
        top_k (int): Number of results to return per collection
        
    Returns:
        str: Formatted information about wheat varieties
    """
    logging.info(f"Searching for query='{query}', variety_type='{variety_type}', top_k={top_k}")

    results = []
    
    if variety_type:
        # Search in specific collection
        try:
            logging.info(f"Getting retriever for collection: {variety_type}")
            retriever = get_chroma_wheat_retriever(variety_type, top_k)
            logging.info(f"Retriever obtained. Searching documents for query: '{query}'")
            results = retriever.get_relevant_documents(query)
            logging.info(f"Retrieved {len(results)} documents for '{query}' in '{variety_type}'.")
        except Exception as e:
            logging.error(f"Error during retrieval from collection '{variety_type}': {e}", exc_info=True)
            results = []
    else:
        # Search in all collections
        logging.info("No variety_type specified, searching all collections.")
        for wheat_type in ["Winter", "Spring", "Durum"]:
            try:
                logging.info(f"Getting retriever for collection: {wheat_type}")
                retriever = get_chroma_wheat_retriever(wheat_type, top_k)
                logging.info(f"Retriever obtained. Searching documents for query: '{query}' in {wheat_type}")
                retrieved_docs = retriever.get_relevant_documents(query)
                results.extend(retrieved_docs)
                logging.info(f"Retrieved {len(retrieved_docs)} documents for '{query}' in '{wheat_type}'.")
            except Exception as e:
                logging.error(f"Error during retrieval from collection '{wheat_type}': {e}", exc_info=True)

    logging.info(f"Total documents found across all searches: {len(results)}")
    
    # Format the results as a string
    if results:
        formatted_response = "🌾 WHEAT VARIETY INFORMATION:\n\n"
        for i, doc in enumerate(results[:top_k], 1):
            formatted_response += f"📋 Variety {i}:\n"
            formatted_response += f"{doc.page_content}\n\n"
            if doc.metadata:
                formatted_response += f"Source: {doc.metadata.get('source', 'Unknown')}\n\n"
        return formatted_response.strip()
    else:
        return "No wheat variety information found for the specified query."
