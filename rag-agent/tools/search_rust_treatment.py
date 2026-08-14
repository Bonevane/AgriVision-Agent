from langchain_core.tools import tool
from core.retriever import get_chroma_rust_treatment_retriever
from langchain_core.documents import Document
from typing import List, Optional
import logging

logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

@tool
def rust_treatment_tool(query: str, top_k: int = 3) -> str:
    """
    Retrieves detailed treatment and prevention information for wheat rust diseases.
    Use this tool to find information about fungicide applications, cultural practices, 
    resistant varieties, and integrated management strategies for wheat leaf rust, stripe rust, and stem rust.
    
    Args:
        query (str): The search query (e.g., "leaf rust treatment", "fungicide application")
        top_k (int): Number of results to return
        
    Returns:
        str: Formatted treatment recommendations and information
    """
    logging.info(f"Searching for rust treatment query='{query}', top_k={top_k}")

    results = []

    try:
        logging.info("Searching rust treatment collections.")
        retriever = get_chroma_rust_treatment_retriever(top_k)
        logging.info(f"Retriever obtained. Searching documents for query: '{query}' in Rust_Treatment")
        retrieved_docs = retriever.get_relevant_documents(query)
        results.extend(retrieved_docs)
        logging.info(f"Retrieved {len(retrieved_docs)} documents for '{query}' in 'Rust_Treatment'.")
    except Exception as e:
        logging.error(f"Error during retrieval from collection Rust_Treatment: {e}", exc_info=True)
        
        # Fallback to mock data if retriever fails
        mock_treatment_info = """
        Wheat Rust Treatment Guidelines:
        
        1. Fungicide Application:
           - Propiconazole: 125-250 ml/acre
           - Tebuconazole: 250-500 ml/acre
           - Timing: Apply at first sign of infection
        
        2. Cultural Practices:
           - Remove volunteer wheat plants
           - Crop rotation with non-host crops
           - Plant resistant varieties
        
        3. Monitoring:
           - Regular field scouting
           - Weather-based disease forecasting
           - Growth stage assessment
        """
        results = [Document(page_content=mock_treatment_info, metadata={"source": "fallback"})]

    logging.info(f"Total treatment documents found: {len(results)}")
    
    # Format the results as a string
    if results:
        formatted_response = "🌾 WHEAT RUST TREATMENT RECOMMENDATIONS:\n\n"
        for i, doc in enumerate(results[:top_k], 1):
            formatted_response += f"📋 Treatment Option {i}:\n"
            formatted_response += f"{doc.page_content}\n\n"
            if doc.metadata:
                formatted_response += f"Source: {doc.metadata.get('source', 'Unknown')}\n\n"
        return formatted_response.strip()
    else:
        return "No treatment information found for the specified query."
